package com.openpane.mini;

import android.graphics.Typeface;
import android.text.*;
import android.text.style.*;
import java.io.IOException;
import java.util.*;
import static com.openpane.mini.MiniDocument.*;
import com.openpane.mini.MiniDocument.Page;
import static com.openpane.mini.PackageReader.*;

final class Word {
    private static final int M=64, W=794, H=1123, BODY=W-2*M;
    private final MiniDocument doc;
    private Map<String,String> links;
    private Page page;
    private int y;
    Word(MiniDocument doc) { this.doc=doc; }

    void load() throws IOException {
        String path="word/document.xml";
        links=doc.source.links(path);
        next();
        doc.source.scan(path,"|p|tbl|",n->{
            if (n.tag.equals("tbl")) table(n); else paragraph(n);
        });
        if (page.items.isEmpty() && doc.pages.size()>1) doc.pages.remove(doc.pages.size()-1);
    }
    private void next() throws IOException { page=doc.add(W,H,"");y=M; }
    private static boolean enabled(Node n) {
        String v=n.attr("val");
        return n!=EMPTY && !"0".equals(v) && !"false".equals(v) && !"none".equals(v);
    }
    private static void span(SpannableStringBuilder s,Object style,int start) {
        s.setSpan(style,start,s.length(),Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
    }
    private void paragraph(Node n) throws IOException {
        Node props=n.child("pPr");
        if (enabled(props.child("pageBreakBefore")) && !page.items.isEmpty()) next();
        String style=props.child("pStyle").attr("val").toLowerCase(Locale.ROOT);
        boolean title=style.startsWith("heading") || style.equals("title") || style.startsWith("标题");
        String align=props.child("jc").attr("val");
        Layout.Alignment a="center".equals(align)?Layout.Alignment.ALIGN_CENTER:
            "right".equals(align)?Layout.Alignment.ALIGN_OPPOSITE:Layout.Alignment.ALIGN_NORMAL;
        SpannableStringBuilder text=new SpannableStringBuilder();
        if (props.child("numPr")!=EMPTY) text.append("•  ");
        for (Node child:n.children) {
            if (child.tag.equals("del")) continue;
            List<Node> runs=child.tag.equals("r")?Collections.singletonList(child):child.all("r");
            for (Node run:runs) {
                Node pr=run.child("rPr");
                for (Node part:run.children) {
                    if (part.tag.equals("br") && "page".equals(part.attr("type"))) {
                        emit(text,title,a); text=new SpannableStringBuilder();
                        if (!page.items.isEmpty()) next();
                    } else if ("drawing".equals(part.tag) || "pict".equals(part.tag)) {
                        emit(text,title,a); text=new SpannableStringBuilder();
                        picture(part);
                    } else if ("t".equals(part.tag) || "br".equals(part.tag) || "tab".equals(part.tag)) {
                        int start=text.length();
                        text.append(part.text());
                        if (start==text.length()) continue;
                        int face=(enabled(pr.child("b"))?Typeface.BOLD:0)|(enabled(pr.child("i"))?Typeface.ITALIC:0);
                        if (face!=0) span(text,new StyleSpan(face),start);
                        if (enabled(pr.child("u"))) span(text,new UnderlineSpan(),start);
                        int sz=pr.child("sz").number("val",0);
                        if (sz>0) span(text,new AbsoluteSizeSpan(Math.min(66,Math.max(10,sz*2/3))),start);
                        if (pr.child("color")!=EMPTY) span(text,new ForegroundColorSpan(color(pr.child("color").attr("val"),INK)),start);
                    }
                }
            }
        }
        if (text.length()==0 && n.child("r")==EMPTY) y+=8;
        emit(text,title,a);
    }
    private void emit(CharSequence text,boolean heading,Layout.Alignment a) throws IOException {
        if (text.length()==0) return;
        check(text.length()<=100000);
        StaticLayout block=layout(text,BODY,heading?23:16,heading?NAVY:INK,heading,a);
        int line=0;
        while (line<block.getLineCount()) {
            int start=block.getLineTop(line);
            if (y+block.getLineBottom(line)-start>H-M) next();
            do { line++; } while (line<block.getLineCount() && y+block.getLineBottom(line)-start<=H-M);
            int height=block.getLineTop(line)-start;
            page.text(block,M,y,start,height);
            y+=height+8;
        }
    }

    private void picture(Node n) throws IOException {
        String path=links.get(n.find("blip").attr("embed"));
        Node extent=n.find("extent");
        float w=extent.decimal("cx",2857500)/9525;
        float h=extent.decimal("cy",1905000)/9525;
        if (w<1 || h<1 || w>100000 || h>100000) return;
        if (path==null) {
            emit("[图形]",false,Layout.Alignment.ALIGN_CENTER);
            return;
        }
        float factor=Math.min(1,Math.min(BODY/w,(H-2*M)/h));
        w*=factor; h*=factor;
        if (y+h>H-M) next();
        page.picture(path,(W-w)/2,y,w,h);
        y+=(int)h+8;
    }

    private void table(Node t) throws IOException {
        List<Node> rows=t.all("tr");
        int cols=t.child("tblGrid").all("gridCol").size();
        for (Node row:rows) {
            int total=0;
            for (Node c:row.all("tc")) total+=spanOf(c);
            cols=Math.max(cols,total);
        }
        if (cols==0) return;
        check(cols<=128);
        int rowNumber=0;
        for (Node row:rows) {
            List<StaticLayout> blocks=new ArrayList<>();
            List<Integer> widths=new ArrayList<>();
            int col=0,lines=1;
            for (Node cell:row.all("tc")) {
                int w=(col+spanOf(cell))*BODY/cols-col*BODY/cols;
                col+=spanOf(cell);
                widths.add(w);
                StringBuilder txt=new StringBuilder();
                for (Node para:cell.all("p")) {
                    if (txt.length()>0) txt.append('\n');
                    txt.append(para.text());
                }
                StaticLayout block=layout(txt,Math.max(1,w-10),cols>9?11:14,INK,rowNumber==0,Layout.Alignment.ALIGN_NORMAL);
                lines=Math.max(lines,block.getLineCount());
                blocks.add(block);
            }
            // Split a very tall row on line boundaries instead of clipping the remainder.
            for (int start=0;start<lines;start+=35) {
                int height=24;
                for (StaticLayout block:blocks) if (block.getLineCount()>start) {
                    height=Math.max(height,10+block.getLineTop(Math.min(start+35,block.getLineCount()))-block.getLineTop(start));
                }
                if (y+height>H-M) next();
                int x=M;
                for (int i=0;i<blocks.size();i++) {
                    int w=widths.get(i);
                    page.box(x,y,w,height,rowNumber==0?0xffe8eef7:0,LINE,false);
                    StaticLayout block=blocks.get(i);
                    if (block.getLineCount()>start) page.text(block,x+5,y+5,block.getLineTop(start),height-10);
                    x+=w;
                }
                y+=height;
            }
            rowNumber++;
        }
        y+=12;
    }
    private int spanOf(Node c) {
        return Math.min(128,Math.max(1,c.child("tcPr").child("gridSpan").number("val",1)));
    }
}
