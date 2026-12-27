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
    private int y,sectionStart;
    private Numbering numbering;
    private boolean backdrop,evenOdd;
    private final Map<String,String> margins=new HashMap<>(),cachedText=new HashMap<>();
    Word(MiniDocument doc) { this.doc=doc; }

    void load() throws IOException {
        String path="word/document.xml";
        links=doc.source.links(path);
        numbering=new Numbering(doc.source);
        if(doc.source.exists("word/settings.xml"))
            doc.source.scan("word/settings.xml","|evenAndOddHeaders|",n->evenOdd=enabled(n));
        next();
        doc.source.scan(path,"|p|tbl|sectPr|",n->{
            if (n.tag.equals("tbl")) table(n);
            else if(n.tag.equals("sectPr")) finishSection(n);
            else {
                paragraph(n);
                Node end=n.child("pPr").child("sectPr");
                if(end!=EMPTY){
                    finishSection(end);
                    if(!"continuous".equals(end.child("type").attr("val"))&&!page.items.isEmpty())next();
                }
            }
        });
        if (page.items.isEmpty() && doc.pages.size()>1) doc.pages.remove(doc.pages.size()-1);
    }
    private void next() throws IOException { page=doc.add(W,H,"");y=M;backdrop=false; }
    private void finishSection(Node section)throws IOException{
        for(Node ref:section.children){
            if(!ref.tag.equals("headerReference")&&!ref.tag.equals("footerReference"))continue;
            String file=links.get(ref.attr("rid"));
            if(file==null)continue;
            if(!cachedText.containsKey(file)){
                StringBuilder words=new StringBuilder();
                doc.source.scan(file,"|p|",p->{
                    String text=p.text().trim();
                    if(text.isEmpty()||words.length()>1000)return;
                    if(words.length()>0)words.append("\t");
                    words.append(text);
                });
                cachedText.put(file,words.toString());
            }
            margins.put(ref.tag+ref.attr("type"),cachedText.get(file));
        }
        for(int i=sectionStart;i<doc.pages.size();i++){
            Page target=doc.pages.get(i);
            if(target.items.isEmpty())continue;
            String type=i==sectionStart&&enabled(section.child("titlePg"))?"first":
                    evenOdd&&i%2==1?"even":"default";
            for(String field:new String[]{"headerReference","footerReference"}){
                String text=margins.get(field+type);
                if(text==null||text.isEmpty())continue;
                String[] parts=text.split("\t+",4);
                int width=BODY/parts.length;
                for(int col=0;col<parts.length;col++){
                    Layout.Alignment alignment=col==0?Layout.Alignment.ALIGN_NORMAL:
                        col==parts.length-1?Layout.Alignment.ALIGN_OPPOSITE:Layout.Alignment.ALIGN_CENTER;
                    StaticLayout block=layout(parts[col],width,13,NAVY,false,alignment);
                    target.text(block,M+col*width,field.startsWith("header")?18:H-M+10,0,42);
                }
            }
        }
        sectionStart=doc.pages.size();
    }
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
        if(inlinePictures(n))return;
        String style=props.child("pStyle").attr("val").toLowerCase(Locale.ROOT);
        boolean title=style.startsWith("heading") || style.equals("title") || style.startsWith("标题");
        String align=props.child("jc").attr("val");
        Layout.Alignment a="center".equals(align)?Layout.Alignment.ALIGN_CENTER:
            "right".equals(align)?Layout.Alignment.ALIGN_OPPOSITE:Layout.Alignment.ALIGN_NORMAL;
        SpannableStringBuilder text=new SpannableStringBuilder();
        text.append(numbering.prefix(props.child("numPr")));
        for (Node child:n.children) {
            if (child.tag.equals("del")) continue;
            List<Node> runs=child.tag.equals("r")?Collections.singletonList(child):child.all("r");
            for (Node run:runs) {
                Node pr=run.child("rPr");
                for (Node part:run.children) {
                    if(part.tag.equals("AlternateContent")&&part.find("drawing")!=EMPTY){
                        picture(part.find("drawing"));
                    } else if (part.tag.equals("br") && "page".equals(part.attr("type"))) {
                        emit(text,title,a); text=new SpannableStringBuilder();
                        next();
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
                        if (pr.child("color")!=EMPTY) {
                            int ink=color(pr.child("color").attr("val"),INK);
                            if(ink==android.graphics.Color.WHITE&&!backdrop)ink=INK;
                            span(text,new ForegroundColorSpan(ink),start);
                        }
                    }
                }
            }
        }
        if(text.length()==0 && n.child("r")==EMPTY){
            int sz=props.child("rPr").child("sz").number("val",0);
            y+=Math.max(8,Math.min(98,sz*4/5));
        }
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

    // Picture-only runs share a baseline in Word. Wrap a whole row before starting a new page.
    private boolean inlinePictures(Node para)throws IOException{
        if(para.find("inline")==EMPTY||para.find("anchor")!=EMPTY||para.find("br")!=EMPTY||
                !para.text().trim().isEmpty())return false;
        List<Node> drawings=new ArrayList<>();
        for(Node run:para.all("r"))for(Node drawing:run.all("drawing")){
            Node inline=drawing.child("inline");
            if(!links.containsKey(inline.find("blip").attr("embed")))return false;
            drawings.add(inline);
        }
        if(drawings.size()<2)return false;
        int count=drawings.size();
        float[] widths=new float[count],heights=new float[count];
        for(int i=0;i<count;i++){
            Node extent=drawings.get(i).child("extent");
            float w=extent.decimal("cx",0)/9525,h=extent.decimal("cy",0)/9525;
            if(w<1||h<1||w>100000||h>100000)return false;
            float factor=Math.min(1,Math.min(BODY/w,(H-2*M)/h));
            widths[i]=w*factor;heights[i]=h*factor;
        }
        for(int first=0;first<count;){
            int last=first;
            float width=0,height=0;
            while(last<count&&(last==first||width+widths[last]<=BODY)){
                width+=widths[last]+4;height=Math.max(height,heights[last++]);
            }
            if(y+height>H-M)next();
            float x=M;
            for(int j=first;j<last;j++){
                String name=links.get(drawings.get(j).find("blip").attr("embed"));
                page.picture(name,x,y+height-heights[j],widths[j],heights[j]);
                x+=widths[j]+4;
            }
            first=last;y+=(int)Math.ceil(height)+6;
        }
        return true;
    }

    private void picture(Node n) throws IOException {
        Node anchor=n.child("anchor");
        String path=links.get(n.find("blip").attr("embed"));
        if(path==null)path=links.get(n.find("imagedata").attr("rid"));
        Node extent=n.find("extent");
        float w=extent.decimal("cx",2857500)/9525;
        float h=extent.decimal("cy",1905000)/9525;
        if (w<1 || h<1 || w>100000 || h>100000) return;
        if(anchor!=EMPTY && ("1".equals(anchor.attr("behindDoc"))||anchor.find("txbxContent")!=EMPTY)){
            Node horizontal=anchor.child("positionH"),vertical=anchor.child("positionV");
            float x=offset(horizontal,W,w,M),top=offset(vertical,H,h,y);
            if(path!=null){
                page.picture(path,x,top,w,h);
                if(w>BODY&&h>H/2)backdrop=true;
            }
            String caption=anchor.find("txbxContent").text();
            if(!caption.isEmpty()) page.text(layout(caption,(int)w,16,backdrop?android.graphics.Color.WHITE:INK,
                    false,Layout.Alignment.ALIGN_CENTER),x,top,0,(int)h);
            if(path!=null||!caption.isEmpty())return;
        }
        if(path==null){
            Node ref=n.find("chart");
            Chart chart=Chart.read(doc.source,links.get(ref.attr("rid")));
            if(chart!=null){
                int height=Math.min(430,Math.max(200,(int)(h*BODY/w)));
                if(y+height>H-M)next();
                chart.place(page,M,y,BODY,height);y+=height+8;
            }else emit("[图形]",false,Layout.Alignment.ALIGN_CENTER);
            return;
        }
        float factor=Math.min(1,Math.min(BODY/w,(H-2*M)/h));
        w*=factor; h*=factor;
        if (y+h>H-M) next();
        page.picture(path,(W-w)/2,y,w,h);
        y+=(int)h+8;
    }

    private static float offset(Node n,int size,float extent,int origin){
        float pos="page".equals(n.attr("relativeFrom"))?0:origin;
        String align=n.child("align").value;
        if(align.equals("right")||align.equals("bottom"))pos=size-extent;
        else if(align.equals("center"))pos=(size-extent)/2;
        try{pos+=Integer.parseInt(n.child("posOffset").value)/9525f;}catch(NumberFormatException ignored){}
        return Math.max(0,Math.min(size-extent,pos));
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
        List<Node> grid=t.child("tblGrid").all("gridCol");
        int[] xs=new int[cols+1];
        double total=0;
        for(Node c:grid)total+=Math.max(1,c.number("w",1));
        boolean useGrid=grid.size()==cols&&total>0;
        double edge=0;
        for(int i=0;i<cols;i++){
            edge+=useGrid?Math.max(1,grid.get(i).number("w",1)):1;
            xs[i+1]=(int)Math.round(edge*(useGrid?Math.min(BODY/total,1/14.0):BODY/(double)cols));
        }
        TableRow current=rows.isEmpty()?null:new TableRow(rows.get(0),xs,true);
        for(int r=0;r<rows.size();r++){
            TableRow following=r+1<rows.size()?new TableRow(rows.get(r+1),xs,false):null;
            // Measure the first data row before committing the header to this page.
            if(r==0 && following!=null && y>M){
                int pair=current.height(0)+following.height(0);
                if(pair<=H-2*M&&y+pair>H-M)next();
            }
            for(int start=0;start<current.lines;start+=35){
                int height=current.height(start);
                if(y+height>H-M&&y>M)next();
                int x=M;
                for(int i=0;i<current.blocks.size();i++){
                    int w=current.widths.get(i);
                    page.box(x,y,w,height,r==0?0xffe8eef7:0,LINE,false);
                    StaticLayout block=current.blocks.get(i);
                    if(block.getLineCount()>start)page.text(block,x+5,y+5,block.getLineTop(start),height-10);
                    x+=w;
                }
                y+=height;
            }
            current=following;
        }
        y+=12;
    }
    private final class TableRow{
        final List<StaticLayout> blocks=new ArrayList<>();
        final List<Integer> widths=new ArrayList<>();
        int lines=1;
        TableRow(Node row,int[] xs,boolean heading){
            int col=0;
            for(Node cell:row.all("tc")){
                int w=xs[col+spanOf(cell)]-xs[col];
                col+=spanOf(cell);
                widths.add(w);
                StringBuilder text=new StringBuilder();
                for(Node para:cell.all("p")){
                    if(text.length()>0)text.append('\n');
                    text.append(para.text());
                }
                StaticLayout block=layout(text,Math.max(1,w-10),xs.length>10?11:14,INK,heading,Layout.Alignment.ALIGN_NORMAL);
                lines=Math.max(lines,block.getLineCount());
                blocks.add(block);
            }
        }
        int height(int start){
            int height=24;
            for(StaticLayout block:blocks)if(block.getLineCount()>start){
                height=Math.max(height,10+block.getLineTop(Math.min(start+35,block.getLineCount()))-block.getLineTop(start));
            }
            return height;
        }
    }
    private int spanOf(Node c) {
        return Math.min(128,Math.max(1,c.child("tcPr").child("gridSpan").number("val",1)));
    }
}
