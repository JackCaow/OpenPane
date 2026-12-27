package com.openpane.mini;

import android.graphics.*;
import android.text.*;
import android.util.LruCache;
import java.io.*;
import java.util.*;
import static com.openpane.mini.PackageReader.check;

/** Offline, read-only OOXML backend. Open, draw and close on a single worker thread. */
public final class MiniDocument implements Closeable {
    public static final long MAX_BYTES = 25L << 20;
    static final int INK = 0xff1b2330, NAVY = 0xff1b3156, LINE=0xffbac5d3;
    final PackageReader source;
    final List<Page> pages = new ArrayList<>();
    private int commands;
    private boolean closed;
    private final LruCache<String, Bitmap> images = new LruCache<String, Bitmap>(8<<20) {
        @Override protected int sizeOf(String s,Bitmap b) { return b.getAllocationByteCount(); }
    };
    private final Set<String> unreadable = new HashSet<>();

    public static boolean supports(String name) {
        String n=name.toLowerCase(Locale.ROOT);
        return n.endsWith(".docx") || n.endsWith(".xlsx") || n.endsWith(".pptx");
    }
    public static MiniDocument open(File file) throws IOException {
        check(supports(file.getName()));
        MiniDocument doc=new MiniDocument(file);
        boolean ok=false;
        try {
            String n=file.getName().toLowerCase(Locale.ROOT);
            if (n.endsWith(".docx")) new Word(doc).load();
            else if (n.endsWith(".xlsx")) new Workbook(doc).load();
            else new Slides(doc).load();
            check(!doc.pages.isEmpty());
            ok=true;
            return doc;
        } catch (RuntimeException ex) {
            throw new IOException("Cannot lay out document",ex);
        } finally { if (!ok) doc.close(); }
    }
    private MiniDocument(File file) throws IOException { source=new PackageReader(file); }
    public int getPageCount() { return pages.size(); }
    public int getWidth(int page) { return pages.get(page).width; }
    public int getHeight(int page) { return pages.get(page).height; }
    /** Empty for paginated text. Spreadsheet pages carry the worksheet name. */
    public String getSection(int page) { return pages.get(page).section; }
    public void drawPage(int index, Canvas canvas) {
        if (closed) throw new IllegalStateException("Document closed");
        Page page=pages.get(index);
        int save=canvas.save();
        try {
            canvas.clipRect(0,0,page.width,page.height);
            for (Command cmd:page.items) cmd.draw(canvas);
        } finally { canvas.restoreToCount(save); }
    }
    @Override public void close() throws IOException {
        closed=true;
        pages.clear();
        images.evictAll();
        source.close();
    }
    interface Command { void draw(Canvas canvas); }
    Page add(int width,int height,String section) throws IOException {
        check(width>0 && height>0 && width<=32768 && height<=32768 && pages.size()<2000);
        Page p=new Page(width,height,section);
        pages.add(p);
        return p;
    }
    static TextPaint paint(float size,int color,boolean bold) {
        TextPaint p=new TextPaint(Paint.ANTI_ALIAS_FLAG|Paint.SUBPIXEL_TEXT_FLAG);
        p.setTextSize(size);
        p.setColor(color);
        p.setTypeface(bold?Typeface.DEFAULT_BOLD:Typeface.DEFAULT);
        return p;
    }
    static StaticLayout layout(CharSequence text,int width,float size,int color,boolean bold,Layout.Alignment align) {
        return StaticLayout.Builder.obtain(text,0,text.length(),paint(size,color,bold),Math.max(1,width))
            .setIncludePad(false).setAlignment(align).setLineSpacing(0,1.08f).build();
    }
    static int color(String value,int fallback) {
        try {
            if (value.length()==8) value=value.substring(2);
            return value.length()==6 ? Color.parseColor("#"+value) : fallback;
        } catch (IllegalArgumentException ex) { return fallback; }
    }
    final class Page {
        final int width,height;
        final String section;
        final List<Command> items=new ArrayList<>();
        Page(int w,int h,String title) { width=w; height=h; section=title; }
        void put(Command cmd) throws IOException {
            check(++commands<=260000);
            items.add(cmd);
        }
        void box(float x,float y,float w,float h,int fill,int edge,boolean ellipse) throws IOException {
            RectF r=new RectF(x,y,x+w,y+h);
            put(c->{
                if (c.quickReject(r,Canvas.EdgeType.AA)) return;
                Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);
                if (fill!=0) {
                    p.setColor(fill);
                    if (ellipse) c.drawOval(r,p); else c.drawRect(r,p);
                }
                if (edge!=0) {
                    p.setStyle(Paint.Style.STROKE); p.setStrokeWidth(.85f); p.setColor(edge);
                    if (ellipse) c.drawOval(r,p); else c.drawRect(r,p);
                }
            });
        }
        void text(StaticLayout layout,float x,float y,int start,int height) throws IOException {
            put(c->{
                int save=c.save();
                if (c.clipRect(x,y,x+layout.getWidth(),y+height)) {
                    c.translate(x,y-start);
                    layout.draw(c);
                }
                c.restoreToCount(save);
            });
        }
        void picture(String path,float x,float y,float w,float h) throws IOException {
            picture(path,x,y,w,h,255);
        }
        void picture(String path,float x,float y,float w,float h,int alpha) throws IOException {
            if (path==null || w<=0 || h<=0) return;
            RectF r=new RectF(x,y,x+w,y+h);
            put(c->{
                if (c.quickReject(r,Canvas.EdgeType.AA)) return;
                Bitmap b=image(path);
                if (b!=null) {
                    Paint filter=new Paint(Paint.FILTER_BITMAP_FLAG);
                    filter.setAlpha(alpha);
                    c.drawBitmap(b,null,r,filter);
                }
                else c.drawText("[图片]",x,y+16,paint(14,NAVY,false));
            });
        }
    }
    Bitmap image(String path) {
        Bitmap old=images.get(path);
        if (old!=null || unreadable.contains(path)) return old;
        BitmapFactory.Options o=new BitmapFactory.Options();
        o.inJustDecodeBounds=true;
        try {
            String ext=path.toLowerCase(Locale.ROOT);
            if(ext.endsWith(".emf")||ext.endsWith(".wmf")){
                try(InputStream input=source.stream(path)){
                    Bitmap vector=Metafile.decode(input);
                    if(vector!=null)images.put(path,vector);
                    else unreadable.add(path);
                    return vector;
                }
            }
            try (InputStream input=source.stream(path)) { BitmapFactory.decodeStream(input,null,o); }
            if (o.outWidth<=0 || o.outHeight<=0 || Math.max(o.outWidth,o.outHeight)>32000) throw new IOException();
            o.inJustDecodeBounds=false;
            o.inSampleSize=1;
            while ((long)o.outWidth*o.outHeight/o.inSampleSize/o.inSampleSize>1600000L) o.inSampleSize*=2;
            try (InputStream input=source.stream(path)) {
                Bitmap b=BitmapFactory.decodeStream(input,null,o);
                if (b!=null) { images.put(path,b);return b; }
            }
        } catch (IOException | RuntimeException ignored) { }
        unreadable.add(path);
        return null;
    }
}
