package com.openpane.mini;

import android.util.Xml;
import org.xmlpull.v1.XmlPullParser;
import java.io.*;
import java.util.*;
import java.util.zip.*;

/** Stream the package in place. No filesystem extraction, DTDs or external relationship loads. */
final class PackageReader implements Closeable {
    private final ZipFile zip;
    private int nodes, chars;
    private long xmlBytes;
    static final class Node {
        final String tag;
        String value = "";
        final List<Node> children = new ArrayList<>();
        final Map<String,String> attrs = new HashMap<>();
        Node(String tag) { this.tag = tag; }
        String attr(String key) { return attrs.getOrDefault(key,""); }
        int number(String key, int fallback) {
            try { return Integer.parseInt(attr(key)); } catch (NumberFormatException e) { return fallback; }
        }
        float decimal(String key, float fallback) {
            try {
                float n = Float.parseFloat(attr(key));
                return Float.isFinite(n) ? n : fallback;
            } catch (NumberFormatException e) { return fallback; }
        }
        Node child(String tag) {
            for (Node c : children) if (c.tag.equals(tag)) return c;
            return EMPTY;
        }
        List<Node> all(String tag) {
            List<Node> result = new ArrayList<>();
            for (Node c : children) if (c.tag.equals(tag)) result.add(c);
            return result;
        }
        String text() {
            StringBuilder s = new StringBuilder();
            append(s);
            return s.toString();
        }
        private void append(StringBuilder s) {
            switch (tag) {
                case "t": s.append(value); return;
                case "br": s.append('\n'); return;
                case "ptab": case "tab": s.append('\t'); return;
                case "rPh": case "del": return;
            }
            for (Node n : children) n.append(s);
        }
        Node find(String tag) {
            if (this.tag.equals(tag)) return this;
            for (Node c : children) {
                Node result = c.find(tag);
                if (result != EMPTY) return result;
            }
            return EMPTY;
        }
    }
    static final Node EMPTY = new Node("");
    static void check(boolean ok) throws IOException {
        if (!ok) throw new IOException("Invalid or oversized document");
    }
    PackageReader(File file) throws IOException {
        check(file.length() > 0 && file.length() <= MiniDocument.MAX_BYTES);
        zip = new ZipFile(file);
        try {
            check(zip.size() <= 6000);
            long total = 0;
            Set<String> names = new HashSet<>();
            for (Enumeration<? extends ZipEntry> it = zip.entries(); it.hasMoreElements();) {
                ZipEntry e = it.nextElement();
                check(names.add(e.getName()) && e.getSize() >= 0 && e.getSize() <= 32L<<20);
                total += e.getSize();
                check(total <= 128L<<20);
            }
        } catch (IOException | RuntimeException ex) {
            close();
            throw ex;
        }
    }
    InputStream stream(String name) throws IOException {
        ZipEntry entry = zip.getEntry(name);
        if (entry == null) throw new FileNotFoundException("Missing document part");
        return zip.getInputStream(entry);
    }
    interface Block { void visit(Node n) throws IOException; }
    // Keep only a selected block (paragraph, table, cell, slide) at a time.
    void scan(String path, String tags, Block visitor) throws IOException {
        ZipEntry e = zip.getEntry(path);
        check(e != null && (xmlBytes += e.getSize()) <= 48L<<20);
        try (InputStream in = stream(path)) {
            XmlPullParser p = Xml.newPullParser();
            p.setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, true);
            p.setFeature(XmlPullParser.FEATURE_PROCESS_DOCDECL, false);
            p.setInput(in,null);
            Deque<Node> stack = new ArrayDeque<>();
            int event, blockNodes=0;
            while ((event=p.nextToken()) != XmlPullParser.END_DOCUMENT) {
                if (event == XmlPullParser.DOCDECL) throw new IOException("DTD unsupported");
                if (event == XmlPullParser.START_TAG) {
                    check(++nodes <= 1200000 && p.getDepth() <= 64 && p.getAttributeCount() <= 96);
                    if (Thread.currentThread().isInterrupted()) throw new InterruptedIOException();
                    if (stack.isEmpty() && !tags.contains("|"+p.getName()+"|")) continue;
                    if (stack.isEmpty()) blockNodes=0;
                    check(++blockNodes<=50000);
                    Node node = new Node(p.getName());
                    for (int i=0;i<p.getAttributeCount();i++) {
                        String key = p.getAttributeName(i);
                        String ns = p.getAttributeNamespace(i);
                        if ("id".equals(key) && ns != null && ns.endsWith("/relationships")) key="rid";
                        node.attrs.put(key,p.getAttributeValue(i));
                    }
                    if (!stack.isEmpty()) stack.peek().children.add(node);
                    stack.push(node);
                } else if (!stack.isEmpty() && event == XmlPullParser.END_TAG) {
                    Node n = stack.pop();
                    if (stack.isEmpty()) visitor.visit(n);
                } else if (!stack.isEmpty() && (event==XmlPullParser.TEXT || event==XmlPullParser.CDSECT || event==XmlPullParser.ENTITY_REF)) {
                    Node n = stack.peek();
                    if (n.tag.equals("t") || n.tag.equals("v") || n.tag.equals("f") || n.tag.equals("formula") ||
                            n.tag.equals("posOffset") || n.tag.equals("align") || n.tag.equals("col") || n.tag.equals("row")) {
                        String t = p.getText();
                        check(t!=null && (chars+=t.length()) <= 4000000 && n.value.length()+t.length()<=65536);
                        n.value += t;
                    }
                }
            }
        } catch (org.xmlpull.v1.XmlPullParserException ex) {
            throw new IOException("Malformed XML",ex);
        }
    }
    boolean exists(String path) { return zip.getEntry(path) != null; }
    Map<String,String> links(String owner) throws IOException {
        int slash=owner.lastIndexOf('/')+1;
        String dir=owner.substring(0,slash);
        String file=dir+"_rels/"+owner.substring(slash)+".rels";
        Map<String,String> targets = new HashMap<>();
        if (exists(file)) scan(file,"|Relationship|",n->{
            String target=n.attr("Target");
            if ("External".equalsIgnoreCase(n.attr("TargetMode")) || target.contains(":") || target.contains("\\")) return;
            Deque<String> parts=new ArrayDeque<>();
            for (String part:(target.startsWith("/") ? target : dir+target).split("/")) {
                if ("..".equals(part)) {
                    if (parts.isEmpty()) return;
                    parts.removeLast();
                } else if (!".".equals(part) && !part.isEmpty()) parts.addLast(part);
            }
            StringBuilder path=new StringBuilder();
            for (String part:parts) {
                if (path.length()>0) path.append('/');
                path.append(part);
            }
            if (exists(path.toString())) targets.put(n.attr("Id"),path.toString());
        });
        return targets;
    }
    @Override public void close() throws IOException { zip.close(); }
}
