package com.openpane.mini;

import java.io.IOException;
import java.util.*;
import android.graphics.*;
import android.text.SpannableStringBuilder;
import android.text.style.ForegroundColorSpan;
import android.text.Layout;
import android.text.StaticLayout;
import static com.openpane.mini.PackageReader.*;
import static com.openpane.mini.MiniDocument.*;
import com.openpane.mini.MiniDocument.Page;

final class Slides {
    final MiniDocument doc;
    private float scale=1f/9525;
    private int height=720;
    private Map<String,String> links;
    private Page page;
    private final Map<String,Template> templates=new HashMap<>();
    private final Map<String,Node> placeholders=new HashMap<>();
    private boolean dark;
    private final class Template {
        final Map<String,String> refs;
        Node bg=EMPTY, tree=EMPTY;
        Template(String file) throws IOException {
            refs=doc.source.links(file);
            doc.source.scan(file,"|bg|spTree|clrMap|overrideClrMapping|",n->{
                if ("bg".equals(n.tag)) bg=n;
                else if (n.tag.equals("clrMap")||n.tag.equals("overrideClrMapping")) lightText="lt1".equals(n.attr("tx1"));
                else tree=n;
            });
        }
        Boolean lightText;
    }
    private Template template(Map<String,String> relations,String folder) throws IOException {
        for(String target:relations.values()) if(target.startsWith(folder) && target.endsWith(".xml")) {
            if(!templates.containsKey(target)) {
                check(templates.size()<128);
                templates.put(target,new Template(target));
            }
            return templates.get(target);
        }
        return null;
    }
    private void background(Node bg) throws IOException {
        int fill=color(bg.find("srgbClr").attr("val"),dark?0xff101725:0xffffffff);
        page.box(0,0,1280,height,fill,0,false);
        final boolean night=dark;
        if(bg.child("bgRef").number("idx",0)==1002) page.put(c->{
            Paint gradient=new Paint();
            gradient.setShader(new RadialGradient(1070,0,1050,night?0xffbbbbbb:0xffeeeeee,
                    night?Color.BLACK:Color.WHITE,Shader.TileMode.CLAMP));
            c.drawRect(0,0,1280,height,gradient);
        });
        Node blip=bg.find("blip");
        int alpha=Math.max(0,Math.min(100000,blip.child("alphaModFix").number("amt",100000)));
        page.picture(links.get(blip.attr("embed")),0,0,1280,height,alpha*255/100000);
    }
    private void layer(Template t) throws IOException {
        if(t==null) return;
        links=t.refs;

        for(Node item:t.tree.children) {
            Node ph=item.find("ph");
            if (ph!=EMPTY && (item.find("xfrm")!=EMPTY || !placeholders.containsKey(ph.attr("idx"))))
                placeholders.put(ph.attr("idx"),item);
        }
        shapes(t.tree,0,0,scale,scale,true);
    }
    Slides(MiniDocument doc) { this.doc=doc; }
    void load() throws IOException {
        String main="ppt/presentation.xml";
        Map<String,String> refs=doc.source.links(main);
        List<String> order=new ArrayList<>();
        doc.source.scan(main,"|sldId|sldSz|",n->{
            if ("sldSz".equals(n.tag)) {
                float w=n.decimal("cx",0);
                check(w>0);
                scale=1280/w;
                height=Math.round(n.decimal("cy",0)*scale);
                check(height>=100 && height<=6000);
            } else {
                String p=refs.get(n.attr("rid"));
                check(p!=null && p.startsWith("ppt/slides/"));
                order.add(p);
            }
        });
        for (String file:order) {
            Map<String,String> slide=doc.source.links(file);
            Template layout=template(slide,"ppt/slideLayouts/");
            Template master=layout==null?null:template(layout.refs,"ppt/slideMasters/");
            page=doc.add(1280,height,"");
            placeholders.clear();
            dark=layout!=null&&layout.lightText!=null?layout.lightText:
                master!=null&&Boolean.TRUE.equals(master.lightText);
            Template background=layout!=null&&layout.bg!=EMPTY?layout:master;
            if(background!=null&&background.bg!=EMPTY){links=background.refs;background(background.bg);}
            // Consume one top-level shape at a time. A slide can have many thousands of paths.
            boolean[] started={false};
            doc.source.scan(file,"|bg|sp|pic|grpSp|graphicFrame|cxnSp|",n->{
                if ("bg".equals(n.tag)) {links=slide;background(n);return;}
                if(!started[0]) {layer(master);layer(layout);started[0]=true;}
                links=slide;
                Node group=new Node("spTree");group.children.add(n);
                shapes(group,0,0,scale,scale,false);
            });
            if (page.items.isEmpty()) page.text(layout("此页需要完整演示软件查看",700,24,NAVY,false,Layout.Alignment.ALIGN_NORMAL),40,40,0,70);
        }
    }
    private void shapes(Node parent,float ox,float oy,float sx,float sy,boolean template) throws IOException {
        for (Node n:parent.children) {
            if (!Arrays.asList("sp","pic","grpSp","graphicFrame","cxnSp").contains(n.tag)) continue;
            Node marker=n.child("nvSpPr").find("ph");
            if(template && marker!=EMPTY) continue;
            Node inherited=marker==EMPTY?EMPTY:placeholders.getOrDefault(marker.attr("idx"),EMPTY);
            Node props=n.child("spPr");
            Node xf=n.tag.equals("grpSp")?n.child("grpSpPr").child("xfrm"):
                n.tag.equals("graphicFrame")?n.child("xfrm"):props.child("xfrm");
            if (xf==EMPTY) xf=inherited.child("spPr").child("xfrm");
            Node off=xf.child("off"),ext=xf.child("ext");
            float x=ox+off.decimal("x",0)*sx,y=oy+off.decimal("y",0)*sy;
            float w=ext.decimal("cx",0)*sx,h=ext.decimal("cy",0)*sy;
            if (xf==EMPTY) {
                boolean heading=n.find("ph").attr("type").toLowerCase(Locale.ROOT).contains("title");
                x=60;y=heading?32:150;w=1160;h=heading?104:height-165;
            }
            if (!(w>0 && h>0 && w<30000 && h<30000 && Math.abs(x)<30000 && Math.abs(y)<30000)) continue;
            if ("grpSp".equals(n.tag)) {
                float gx=w/Math.max(1,xf.child("chExt").decimal("cx",1));
                float gy=h/Math.max(1,xf.child("chExt").decimal("cy",1));
                shapes(n,x-gx*xf.child("chOff").decimal("x",0),y-gy*xf.child("chOff").decimal("y",0),gx,gy,template);
                continue;
            }
            Node pigment=props.child("solidFill");
            int fill=solid(pigment,0);
            if("bg1".equals(pigment.child("schemeClr").attr("val")))fill=dark?Color.BLACK:Color.WHITE;
            if(fill!=0){
                int opacity=Math.max(0,Math.min(100000,pigment.find("alpha").number("val",100000)));
                fill=(fill&0xffffff)|((opacity*255/100000)<<24);
            }
            int edge=color(props.child("ln").find("srgbClr").attr("val"),0);
            Node geom=props.find("pathLst");
            if(geom!=EMPTY && fill!=0) drawPath(geom,x,y,w,h,fill);
            else if (fill!=0 || edge!=0) page.box(x,y,w,h,fill,edge,props.child("prstGeom").attr("prst").equals("ellipse"));
            String img=links.get(n.find("blip").attr("embed"));
            if(img!=null){
                Node blip=n.find("blip");
                int alpha=Math.max(0,Math.min(100000,blip.child("alphaModFix").number("amt",100000)));
                if(props.find("tile")!=EMPTY)tile(img,x,y,w,h,alpha,"rtTriangle".equals(props.child("prstGeom").attr("prst")));
                else page.picture(img,x,y,w,h,alpha*255/100000);
            }
            Node body=n.child("txBody");
            float at=y+5;
            List<Node> paragraphs=body.all("p");
            for (Node p:paragraphs) {
                Node run=p.find("rPr");
                boolean title=marker.attr("type").endsWith("Title")||marker.attr("type").equals("title");
                float size=Math.min(135,Math.max(10,run.decimal("sz",title?3400:1800)*127*scale));
                Node solid=run.child("solidFill");
                String scheme=solid.child("schemeClr").attr("val");
                boolean light=fill!=0?Color.luminance(fill)<.35f:dark;
                // Resolve background-coloured text against the actual box or backdrop.
                if ("bg1".equals(scheme) && fill!=0) light=android.graphics.Color.luminance(fill)<.4f;
                if ("dk1".equals(scheme)) light=false;
                if ("lt1".equals(scheme)) light=true;
                int ink=color(solid.child("srgbClr").attr("val"),light?0xffffffff:INK);
                String justification=p.child("pPr").attr("algn");
                if(justification.isEmpty()) justification=inherited.find("lvl1pPr").attr("algn");
                Layout.Alignment align="ctr".equals(justification) ? Layout.Alignment.ALIGN_CENTER:
                    "r".equals(justification)?Layout.Alignment.ALIGN_OPPOSITE:Layout.Alignment.ALIGN_NORMAL;
                if(title&&justification.isEmpty())align=Layout.Alignment.ALIGN_CENTER;
                CharSequence value=rich(p,light?Color.WHITE:INK);
                if(p.find("fld")!=EMPTY)value=p.text().replace("<#>",Integer.toString(doc.pages.size()));
                StaticLayout block=layout(value,(int)w-16,size,ink,"1".equals(run.attr("b")),align);
                if(paragraphs.size()==1){
                    while(size>10 && block.getHeight()>h-5){
                        size*=.92f;
                        block=layout(value,(int)w-16,size,ink,"1".equals(run.attr("b")),align);
                    }
                }
                if (at>=y+h) break;
                page.text(block,x+8,at,0,Math.min(block.getHeight(),(int)(y+h-at)));
                at+=block.getHeight();
            }
            if (n.tag.equals("graphicFrame") && img==null) {
                Node table=n.find("tbl");
                if(table!=EMPTY){table(table,x,y,w,h);continue;}
                Chart chart=Chart.read(doc.source,links.get(n.find("chart").attr("rid")));
                if(chart!=null){chart.place(page,x,y,w,h);continue;}
                if(!inDiagram && diagram(n,x,y,sx,sy))continue;
                page.text(layout("图示无可用缓存，请使用完整 Office 查看",(int)w,18,NAVY,false,Layout.Alignment.ALIGN_NORMAL),x,y,0,(int)h);
            }
        }
    }
    private boolean inDiagram;
    private boolean diagram(Node frame,float x,float y,float sx,float sy)throws IOException{
        String data=links.get(frame.find("relIds").attr("dm"));
        if(data==null)return false;
        String[] drawing={null};
        doc.source.scan(data,"|dataModelExt|",n->drawing[0]=links.get(n.attr("relId")));
        if(drawing[0]==null)return false;
        inDiagram=true;
        try{ doc.source.scan(drawing[0],"|spTree|",tree->shapes(tree,x,y,sx,sy,false)); }
        finally{ inDiagram=false; }
        return true;
    }
    private static int solid(Node fill,int fallback){
        String scheme=fill.child("schemeClr").attr("val");
        if(scheme.matches("accent[1-6]"))return Chart.COLORS[scheme.charAt(6)-'1'];
        if(scheme.equals("dk1"))return Color.BLACK;
        if(scheme.equals("lt1"))return Color.WHITE;
        return color(fill.child("srgbClr").attr("val"),fallback);
    }
    private static CharSequence rich(Node p,int fallback){
        SpannableStringBuilder s=new SpannableStringBuilder();
        for(Node run:p.children){
            int start=s.length();
            s.append(run.text());
            if(start==s.length())continue;
            int ink=solid(run.child("rPr").child("solidFill"),fallback);
            s.setSpan(new ForegroundColorSpan(ink),start,s.length(),SpannableStringBuilder.SPAN_EXCLUSIVE_EXCLUSIVE);
        }
        return s;
    }
    private void table(Node table,float x,float y,float w,float h)throws IOException{
        List<Node> rows=table.all("tr"),grid=table.child("tblGrid").all("gridCol");
        if(rows.isEmpty()||grid.isEmpty())return;
        float total=0,units=0;
        for(Node col:grid)total+=Math.max(1,col.decimal("w",1));
        for(Node row:rows)units+=Math.max(1,row.decimal("h",1));
        float[] xs=new float[grid.size()+1];xs[0]=x;
        for(int i=0;i<grid.size();i++)xs[i+1]=xs[i]+w*Math.max(1,grid.get(i).decimal("w",1))/total;
        boolean first="1".equals(table.child("tblPr").attr("firstRow"));
        int r=0;
        for(Node row:rows){
            float rh=h*Math.max(1,row.decimal("h",1))/units;
            int col=0;boolean head=first&&r==0;
            for(Node cell:row.all("tc")){
                if(col>=grid.size())break;
                int start=col++;
                if("1".equals(cell.attr("hMerge"))||"1".equals(cell.attr("vMerge")))continue;
                float cw=xs[start+Math.max(1,Math.min(grid.size()-start,cell.number("gridSpan",1)))]-xs[start];
                int fill=solid(cell.child("tcPr").child("solidFill"),head?Chart.COLORS[0]:Color.WHITE);
                page.box(xs[start],y,cw,rh,fill,Chart.COLORS[0],false);
                SpannableStringBuilder text=new SpannableStringBuilder();
                for(Node p:cell.child("txBody").all("p")){
                    if(text.length()>0)text.append('\n');
                    text.append(rich(p,head?Color.WHITE:INK));
                }
                StaticLayout lines=layout(text,(int)cw-14,Math.max(8,Math.min(21,rh*.56f)),INK,head,Layout.Alignment.ALIGN_NORMAL);
                page.text(lines,xs[start]+7,y+Math.max(0,(rh-lines.getHeight())/2),0,(int)rh);
            }
            y+=rh;r++;
        }
    }
    private void tile(String img,float x,float y,float w,float h,int alpha,boolean triangle)throws IOException{
        page.put(c->{
            Bitmap bitmap=doc.image(img);
            if(bitmap==null)return;
            int save=c.save();c.translate(x,y);
            if(triangle){
                Path mask=new Path();mask.moveTo(0,0);mask.lineTo(w,h);mask.lineTo(0,h);mask.close();c.clipPath(mask);
            }
            Paint paint=new Paint();paint.setAlpha(alpha*255/100000);
            paint.setShader(new BitmapShader(bitmap,Shader.TileMode.REPEAT,Shader.TileMode.REPEAT));
            c.drawRect(0,0,w,h,paint);c.restoreToCount(save);
        });
    }
    private void drawPath(Node geom,float x,float y,float w,float h,int fill)throws IOException{
        Path shape=new Path();
        for(Node path:geom.all("path")){
            float dx=w/Math.max(1,path.decimal("w",w)),dy=h/Math.max(1,path.decimal("h",h));
            for(Node segment:path.children){
                Node pt=segment.child("pt");
                float px=x+dx*pt.decimal("x",0),py=y+dy*pt.decimal("y",0);
                if(segment.tag.equals("moveTo"))shape.moveTo(px,py);
                if(segment.tag.equals("lnTo"))shape.lineTo(px,py);
                if(segment.tag.equals("close"))shape.close();
            }
        }
        if(!shape.isEmpty())page.put(c->{Paint p=new Paint(Paint.ANTI_ALIAS_FLAG);p.setColor(fill);c.drawPath(shape,p);});
    }
}
