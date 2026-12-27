package com.openpane.mini;

import android.graphics.*;
import java.io.IOException;
import java.text.*;
import java.util.*;
import static com.openpane.mini.PackageReader.*;
import static com.openpane.mini.MiniDocument.*;

/** Draw the saved chart series. Never evaluate workbook expressions or load external data. */
final class Chart {
    static final int[] COLORS={0xff4472c4,0xffd65a49,0xff60a05b,0xff9564b2,0xff2d9fb8,0xffed9445};
    private final List<Series> series=new ArrayList<>();
    private final List<String> categories=new ArrayList<>();
    private String title="",type="";
    private boolean horizontal;
    private int count;
    private double lo=0,hi=0;
    private static class Series {
        String name;
        int ink;
        final Map<Integer,Double> points=new TreeMap<>();
    }
    static Chart read(PackageReader source,String file) throws IOException {
        if(file==null) return null;
        Chart chart=new Chart();
        source.scan(file,"|chart|",chart::parse);
        return chart;
    }
    private static String label(Node n) {
        String text=n.text().trim();
        return text.isEmpty()?n.find("v").value:text;
    }
    private void parse(Node root) throws IOException {
        title=label(root.child("title"));
        for(Node plot:root.child("plotArea").children) {
            if(!plot.tag.endsWith("Chart")) continue;
            if(!type.isEmpty()) {type="combo";continue;}
            type=plot.tag;
            horizontal="bar".equals(plot.child("barDir").attr("val"));
            if(plot.child("grouping").attr("val").toLowerCase(Locale.ROOT).contains("stacked")) type="stacked";
            for(Node s:plot.all("ser")) {
                if(series.size()>=64){type="oversize";break;}
                Series row=new Series();
                row.ink=color(s.child("spPr").find("srgbClr").attr("val"),COLORS[series.size()%COLORS.length]);
                row.name=label(s.child("tx"));
                if(row.name.isEmpty()) row.name="系列 "+(series.size()+1);
                Node cat=s.child("cat");
                for(Node item:cat.children) {
                    Node cache=item.tag.endsWith("Ref")?item.find(item.tag.startsWith("num")?"numCache":"strCache"):item;
                    for(Node pt:cache.all("pt")){
                        int i=pt.number("idx",-1);
                        if(i<0||i>=4096)continue;
                        while(categories.size()<=i)categories.add("");
                        categories.set(i,pt.child("v").value);
                    }
                }
                Node values=s.child("val");
                Node cache=values.find("numCache");
                if(cache==EMPTY)cache=values.find("numLit");
                for(Node point:cache.all("pt")) {
                    int i=point.number("idx",-1);
                    if(i<0||i>=4096){type="oversize";continue;}
                    try {
                        double v=Double.parseDouble(point.child("v").value);
                        if(!Double.isFinite(v)||Math.abs(v)>1e100)continue;
                        lo=Math.min(lo,v);hi=Math.max(hi,v);
                        row.points.put(i,v);count=Math.max(count,i+1);
                    }catch(NumberFormatException ignored){}
                }
                series.add(row);
            }
        }
    }
    private String category(int i){
        return i<categories.size()&&!categories.get(i).isEmpty()?categories.get(i):String.valueOf(i+1);
    }
    void place(MiniDocument.Page page,float x,float y,float w,float h) throws IOException {
        if(w<=0||h<=0)return;
        page.put(c->{
            if(c.quickReject(x,y,x+w,y+h,Canvas.EdgeType.AA))return;
            int save=c.save();
            c.clipRect(x,y,x+w,y+h);c.translate(x,y);c.scale(w/800,h/440);
            draw(c);c.restoreToCount(save);
        });
    }
    private void draw(Canvas c) {
        Paint p=paint(17,INK,false);
        p.setColor(Color.WHITE);c.drawRect(0,0,800,440,p);
        String heading=title.isEmpty()&&series.size()==1?series.get(0).name:title;
        p.setColor(NAVY);p.setTextSize(24);p.setTextAlign(Paint.Align.CENTER);
        c.drawText(heading,400,33,p);
        p.setTextSize(16); p.setTextAlign(Paint.Align.LEFT);
        DecimalFormat fmt=new DecimalFormat("0.####",DecimalFormatSymbols.getInstance(Locale.US));
        if(count==0||!Arrays.asList("lineChart","barChart","areaChart","pieChart").contains(type)){
            c.drawText(count==0?"无可用图表缓存，请用完整 Office 查看":"该图表需使用完整 Office 查看",180,210,p);return;
        }
        if(type.equals("pieChart")){
            Series s=series.get(0);double sum=0;
            for(double value:s.points.values())sum+=Math.abs(value);
            if(sum==0){c.drawText("合计为 0",300,210,p);return;}
            float start=-90;
            for(Map.Entry<Integer,Double> e:s.points.entrySet()){
                int i=e.getKey();float angle=(float)(Math.abs(e.getValue())/sum*360);
                p.setColor(COLORS[i%COLORS.length]);c.drawArc(112,58,462,408,start,angle,true,p);
                if(i<14) legend(c,p,i,category(i)+"   "+fmt.format(e.getValue()));
                start+=angle;
            }return;
        }
        float left=horizontal?115:74,top=65,right=618,bottom=390;
        double span=hi==lo?1:hi-lo;
        float dx=right-left,dy=bottom-top;
        float base=(float)(-lo/span);
        for(int i=0;i<=5;i++){
            float f=i/5f,xx=left+dx*f,yy=bottom-dy*f;
            p.setColor(LINE);
            if(horizontal)c.drawLine(xx,top,xx,bottom,p);else c.drawLine(left,yy,right,yy,p);
            p.setColor(INK);p.setTextAlign(horizontal?Paint.Align.CENTER:Paint.Align.RIGHT);
            c.drawText(fmt.format(lo+span*f),horizontal?xx:left-9,horizontal?bottom+24:yy+5,p);
        }
        boolean bar=type.equals("barChart");
        float step=(horizontal?dy:dx)/(bar?count:Math.max(1,count-1));
        int stride=Math.max(1,(count+8)/10);
        for(int i=0;i<count;i+=stride) {
            float u=(i+(bar?.5f:0))*step;
            p.setTextAlign(horizontal?Paint.Align.RIGHT:Paint.Align.CENTER);
            c.drawText(category(i),horizontal?left-8:left+u,horizontal?bottom-u+6:bottom+24,p);
        }
        for(int j=0;j<series.size();j++){
            Series row=series.get(j);p.setColor(row.ink);p.setTextAlign(Paint.Align.LEFT);
            if(j<14)legend(c,p,j,row.name);
            Path path=new Path();float lastX=0;
            float bw=step*.7f/series.size();
            int prev=-2;
            for(Map.Entry<Integer,Double> e:row.points.entrySet()){
                int i=e.getKey();float f=(float)((e.getValue()-lo)/span),x=left+step*i,y=bottom-f*dy;
                if(bar){
                    float offset=i*step+step*.15f+j*bw;
                    if(horizontal)c.drawRect(left+dx*Math.min(base,f),bottom-offset-bw,left+dx*Math.max(base,f),bottom-offset,p);
                    else c.drawRect(left+offset,Math.min(y,bottom-base*dy),left+offset+bw,Math.max(y,bottom-base*dy),p);
                    if(count*series.size()<=16){
                        p.setColor(INK);p.setTextAlign(horizontal?Paint.Align.LEFT:Paint.Align.CENTER);
                        c.drawText(fmt.format(e.getValue()),horizontal?left+dx*f+4:left+offset+bw/2,horizontal?bottom-offset-bw/2+5:y-4,p);
                        p.setColor(row.ink);
                    }
                }else {
                    if(type.equals("lineChart")){
                        if(i!=prev+1)path.moveTo(x,y);else path.lineTo(x,y);
                        if(count<70)c.drawCircle(x,y,4,p);
                    }else {
                        if(i!=prev+1){if(prev>=0)path.lineTo(lastX,bottom-base*dy);path.moveTo(x,bottom-base*dy);}
                        path.lineTo(x,y);
                    }
                    lastX=x;prev=i;
                }
            }
            if(!bar){
                if(type.equals("areaChart")){path.lineTo(lastX,bottom-base*dy);path.close();}
                else {p.setStyle(Paint.Style.STROKE);p.setStrokeWidth(3);}
                c.drawPath(path,p);p.setStyle(Paint.Style.FILL);p.setStrokeWidth(1);
            }
        }
    }
    private void legend(Canvas c,Paint p,int i,String name){
        float y=85+24*i;
        c.drawRect(645,y-12,658,y+1,p);
        int color=p.getColor();p.setColor(INK);c.drawText(name,664,y,p);p.setColor(color);
    }
}
