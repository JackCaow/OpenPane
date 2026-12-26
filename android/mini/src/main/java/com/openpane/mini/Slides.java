package com.openpane.mini;

import java.io.IOException;
import java.util.*;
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
            doc.source.scan(file,"|bg|spTree|clrMap|",n->{
                if ("bg".equals(n.tag)) bg=n;
                else if ("clrMap".equals(n.tag)) lightText="lt1".equals(n.attr("tx1"));
                else tree=n;
            });
        }
        boolean lightText;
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
        Node blip=bg.find("blip");
        int alpha=Math.max(0,Math.min(100000,blip.child("alphaModFix").number("amt",100000)));
        page.picture(links.get(blip.attr("embed")),0,0,1280,height,alpha*255/100000);
    }
    private void layer(Template t) throws IOException {
        if(t==null) return;
        links=t.refs;
        if (t.bg!=EMPTY) background(t.bg);
        for(Node item:t.tree.children) {
            Node ph=item.find("ph");
            if (ph!=EMPTY) placeholders.put(ph.attr("idx"),item);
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
            dark=master!=null && master.lightText;
            layer(master);
            layer(layout);
            links=slide;
            doc.source.scan(file,"|bg|spTree|",n->{
                if ("bg".equals(n.tag)) {
                    background(n);
                } else shapes(n,0,0,scale,scale,false);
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
            int fill=color(props.child("solidFill").child("srgbClr").attr("val"),0);
            int edge=color(props.child("ln").find("srgbClr").attr("val"),0);
            if (fill!=0 || edge!=0) page.box(x,y,w,h,fill,edge,props.child("prstGeom").attr("prst").equals("ellipse"));
            String img=links.get(n.find("blip").attr("embed"));
            if (img!=null) page.picture(img,x,y,w,h);
            Node body=n.child("txBody");
            float at=y+5;
            for (Node p:body.all("p")) {
                Node run=p.find("rPr");
                float size=Math.min(135,Math.max(10,run.decimal("sz",1800)*127*scale));
                Node solid=run.child("solidFill");
                String scheme=solid.child("schemeClr").attr("val");
                boolean light=dark;
                // Resolve background-coloured text against the actual box or backdrop.
                if ("bg1".equals(scheme) && fill!=0) light=android.graphics.Color.luminance(fill)<.4f;
                if ("dk1".equals(scheme)) light=false;
                if ("lt1".equals(scheme)) light=true;
                int ink=color(solid.child("srgbClr").attr("val"),light?0xffffffff:INK);
                String justification=p.child("pPr").attr("algn");
                if(justification.isEmpty()) justification=inherited.find("lvl1pPr").attr("algn");
                Layout.Alignment align="ctr".equals(justification) ? Layout.Alignment.ALIGN_CENTER:
                    "r".equals(justification)?Layout.Alignment.ALIGN_OPPOSITE:Layout.Alignment.ALIGN_NORMAL;
                StaticLayout block=layout(p.text().replace("<#>",Integer.toString(doc.pages.size())),(int)w-16,size,ink,"1".equals(run.attr("b")),align);
                if (at>=y+h) break;
                page.text(block,x+8,at,0,Math.min(block.getHeight(),(int)(y+h-at)));
                at+=block.getHeight();
            }
            if (n.tag.equals("graphicFrame") && img==null) {
                String text=n.find("tbl")!=EMPTY?n.find("tbl").text():"[图表或图示]";
                page.text(layout(text,(int)w,18,NAVY,false,Layout.Alignment.ALIGN_NORMAL),x,y,0,(int)h);
            }
        }
    }
}
