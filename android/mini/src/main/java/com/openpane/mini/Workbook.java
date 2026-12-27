package com.openpane.mini;

import android.graphics.*;
import android.text.TextPaint;
import android.text.Layout;
import android.text.StaticLayout;
import android.util.SparseIntArray;
import java.io.IOException;
import java.math.BigDecimal;
import java.text.*;
import java.util.*;
import static com.openpane.mini.PackageReader.*;
import static com.openpane.mini.MiniDocument.*;
import com.openpane.mini.MiniDocument.Page;

/** A sparse grid split into addressable page bands. Only saved values are displayed. */
final class Workbook {
    private final MiniDocument doc;
    private final List<String> strings=new ArrayList<>();
    private final List<Integer> formats=new ArrayList<>();
    private final Map<Integer,String> custom=new HashMap<>();
    private final List<Integer> highlights=new ArrayList<>();
    private int totalMerges,formatChecks;
    private boolean date1904;
    private int cellCount;
    private static final int ROWS=40,COLS=12,CW=140,RH=32,X=66,Y=76;
    private final TextPaint ink=paint(15,INK,false),head=paint(15,NAVY,true);
    Workbook(MiniDocument doc) { this.doc=doc; }

    void load() throws IOException {
        String main="xl/workbook.xml";
        Map<String,String> links=doc.source.links(main);
        if (doc.source.exists("xl/sharedStrings.xml")) doc.source.scan("xl/sharedStrings.xml","|si|",n->{
            check(strings.size()<120000);
            strings.add(n.text());
        });
        if (doc.source.exists("xl/styles.xml")) doc.source.scan("xl/styles.xml","|numFmt|cellXfs|dxf|",n->{
            if(n.tag.equals("dxf")){
                Node fill=n.child("fill").child("patternFill");
                highlights.add(color(fill.child("bgColor").attr("rgb"),color(fill.child("fgColor").attr("rgb"),0)));
                return;
            }
            if ("numFmt".equals(n.tag)) custom.put(n.number("numFmtId",-1),n.attr("formatCode"));
            else for (Node style:n.all("xf")) formats.add(style.number("numFmtId",0));
        });
        doc.source.scan(main,"|workbookPr|sheet|",n->{
            if ("workbookPr".equals(n.tag)) {
                date1904="1".equals(n.attr("date1904")) || "true".equals(n.attr("date1904"));
                return;
            }
            if (n.attr("state").toLowerCase(Locale.ROOT).contains("hidden")) return;
            String path=links.get(n.attr("rid"));
            check(path!=null);
            if (path.startsWith("xl/worksheets/")||path.startsWith("xl/chartsheets/")) new Sheet(n.attr("name")).load(path);
        });
    }
    private String value(Node c) throws IOException {
        String type=c.attr("t"),s=c.child("v").value;
        if ("inlineStr".equals(type)) return c.child("is").text();
        if ("s".equals(type)) {
            int i=Integer.parseInt(s);
            check(i>=0 && i<strings.size());
            return strings.get(i);
        }
        if (s.isEmpty()) return c.child("f")!=EMPTY?"[未缓存]":"";
        if ("b".equals(type)) return "1".equals(s)?"TRUE":"FALSE";
        if (!type.isEmpty() && !"n".equals(type)) return s;
        int index=c.number("s",0);
        int id=index>=0 && index<formats.size()?formats.get(index):0;
        String pattern=custom.getOrDefault(id,"");
        try {
            BigDecimal num=new BigDecimal(s);
            if (Math.abs((long)num.scale())>300 || s.length()>256) return s;
            if ((id>=14 && id<=22) || pattern.toLowerCase(Locale.ROOT).contains("yy")) {
                double days=num.doubleValue();
                if (days<0 || days>2958465) return s;
                if (!date1904 && (long)days==60 && id!=18 && id!=19 && id!=20 && id!=21) return "1900-02-29";
                long epoch=date1904?24107:days<60?25568:25569;
                SimpleDateFormat date=new SimpleDateFormat(id>=18 && id<=21?"HH:mm:ss":
                    id==22 || pattern.contains(":")?"yyyy-MM-dd HH:mm:ss":"yyyy-MM-dd",Locale.ROOT);
                date.setTimeZone(TimeZone.getTimeZone("UTC"));
                return date.format(new Date(Math.round((days-epoch)*86400000)));
            }
            switch(id) {
                case 1: pattern="0";break;
                case 2: pattern="0.00";break;
                case 3: pattern="#,##0";break;
                case 4: pattern="#,##0.00";break;
                case 9: pattern="0%";break;
                case 10: pattern="0.00%";break;
            }
            // Parse only a whitelisted Excel numeric subset. Round the decimal cache, never a double.
            if(pattern.length()<=160){
                String[] sections=pattern.split(";",-1);
                boolean negative=num.signum()<0 && sections.length>1 && !sections[1].isEmpty();
                String mask=sections[negative?1:0].replaceAll("(?i)\\[(?:red|black|blue|green|white)\\]","")
                    .replaceAll("\\[\\$([^\\]\\-]{1,5})(?:-[a-fA-F0-9]+)?\\]","$1")
                    .replaceAll("[_*].","").replace("\\","").replace("\"","").trim();
                if(mask.matches("[ ($€¥￥£₹+\\-]*[0#,]+(\\.[0#]+)?%?[ )$€¥￥£₹]*")){
                    DecimalFormat f=new DecimalFormat(mask,DecimalFormatSymbols.getInstance(Locale.US));
                    f.setRoundingMode(java.math.RoundingMode.HALF_UP);
                    return f.format(negative?num.abs():num);
                }
            }
            return num.stripTrailingZeros().toPlainString();
        } catch (IllegalArgumentException ex) { return s; }
    }
    private static int address(String ref) throws IOException {
        int col=0,k=0;
        while (k<ref.length() && ref.charAt(k)>='A' && ref.charAt(k)<='Z') col=col*26+ref.charAt(k++)-'A'+1;
        check(k<=3 && col>=1 && col<=16384);
        int row=Integer.parseInt(ref.substring(k));
        check(row>=1 && row<=50000);
        return (row-1)*16384+(col-1);
    }
    private static String letter(int value) {
        String s="";
        for (int i=value+1;i>0;i=(i-1)/26) s=(char)('A'+(i-1)%26)+s;
        return s;
    }
    private static int id(int r,int c) { return r*16384+c; }
    private final class Sheet {
        final String name;
        final Map<Integer,String> values=new HashMap<>();
        final SparseIntArray merges=new SparseIntArray();
        final List<Rule> rules=new ArrayList<>();
        final List<Chart> charts=new ArrayList<>();
        final int[] widths=new int[512];
        final Map<Integer,BitSet> covered=new HashMap<>();
        final Map<Integer,String> pictures=new HashMap<>();
        int rows=1,cols=1,mergeArea;
        Sheet(String name) { this.name=name; Arrays.fill(widths,CW); }
        void load(String file) throws IOException {
            Map<String,String> rels=doc.source.links(file);
            doc.source.scan(file,"|c|mergeCell|drawing|conditionalFormatting|",n->{
                if(n.tag.equals("drawing")){
                    String drawing=rels.get(n.attr("rid"));
                    if(drawing==null) return;
                    Map<String,String> refs=doc.source.links(drawing);
                    doc.source.scan(drawing,"|twoCellAnchor|oneCellAnchor|absoluteAnchor|",node->{
                        Node from=node.child("from");
                        String picture=refs.get(node.child("pic").find("blip").attr("embed"));
                        if(picture!=null&&from!=EMPTY){
                            try{
                                int r=Integer.parseInt(from.child("row").value),c=Integer.parseInt(from.child("col").value);
                                if(r>=0&&r<50000&&c>=0&&c<512){
                                    int key=id(r,c);
                                    include(key);pictures.put(key,picture);
                                }
                            }catch(NumberFormatException ignored){}
                        }
                        Chart chart=Chart.read(doc.source,refs.get(node.find("chart").attr("rid")));
                        if(chart!=null) charts.add(chart);
                    });
                    return;
                }
                if(n.tag.equals("conditionalFormatting")){
                    for(Node rule:n.all("cfRule")){
                        int idx=rule.number("dxfId",-1);
                        if(idx<0||idx>=highlights.size()||highlights.get(idx)==0)continue;
                        for(String range:n.attr("sqref").trim().split(" +")){
                            if(rules.size()>=128)break;
                            String[] ends=range.replace("$","").split(":");
                            try {rules.add(new Rule(address(ends[0]),address(ends[ends.length-1]),rule,highlights.get(idx)));}
                            catch(IOException|RuntimeException unsupported){ /* Entire-column references. */ }
                        }
                    }
                    return;
                }
                if (n.tag.equals("c")) {
                    String s=value(n);
                    if (s.isEmpty()) return;
                    check(++cellCount<=100000);
                    int key=address(n.attr("r"));
                    include(key);
                    values.put(key,s);
                    int col=key%16384;
                    widths[col]=Math.max(widths[col],Math.min(cols<=2?540:330,16+(int)head.measureText(s)));
                } else {
                    String[] parts=n.attr("ref").split(":");
                    if (parts.length!=2) return;
                    int start=address(parts[0]),end=address(parts[1]);
                    include(start);include(end);
                    check(end/16384>=start/16384 && end%16384>=start%16384 && ++totalMerges<=100000);
                    long area=(long)(end/16384-start/16384+1)*(end%16384-start%16384+1);
                    check(area<=500000-mergeArea);
                    mergeArea+=(int)area;
                    merges.put(start,end);
                    for(int r=start/16384;r<=end/16384;r++){
                        int left=start%16384+(r==start/16384?1:0);
                        if(left<=end%16384) covered.computeIfAbsent(r/ROWS,b->new BitSet())
                            .set((r%ROWS)*512+left,(r%ROWS)*512+end%16384+1);
                    }
                }
            });
            check((long)rows*cols<=500000);
            if(!values.isEmpty()||!pictures.isEmpty()||charts.isEmpty()||merges.size()>0){
                for(int r=0;r<rows;r+=ROWS)for(int c=0;c<cols;c+=COLS)band(r,c);
            }
            for(int i=0;i<charts.size();i+=2){
                int count=Math.min(2,charts.size()-i);
                Page page=doc.add(848,472*count+46,name);
                page.put(c->c.drawText(name,20,30,head));
                for(int n=0;n<count;n++)charts.get(i+n).place(page,24,46+n*472,800,440);
            }
        }
        private void include(int key) throws IOException {
            check(key>=0 && key/16384<50000 && key%16384<512);
            rows=Math.max(rows,key/16384+1); cols=Math.max(cols,key%16384+1);
        }
        void band(int r0,int c0) throws IOException {
            int nc=Math.min(COLS,cols-c0),nr=Math.min(ROWS,rows-r0);
            BitSet masked=covered.get(r0/ROWS);
            int[] xs=new int[nc+1],ys=new int[nr+1];
            xs[0]=X;ys[0]=Y;
            for(int i=0;i<nc;i++) xs[i+1]=xs[i]+widths[c0+i];
            Map<Integer,StaticLayout> wrapped=new HashMap<>();
            Map<Integer,Integer> colors=new HashMap<>();
            for(int i=0;i<nr;i++){
                int height=RH;
                for(int j=0;j<nc;j++){
                    int k=id(r0+i,c0+j);
                    if(pictures.containsKey(k))height=Math.max(height,90);
                    String value=values.get(k);
                    if(value==null) continue;
                    int w=xs[Math.min(nc,merges.get(k,k)%16384-c0+1)]-xs[j]-14;
                    if(value.contains("\n")||head.measureText(value)>w){
                        StaticLayout block=layout(value,w,15,INK,i+r0==0,Layout.Alignment.ALIGN_NORMAL);
                        wrapped.put(k,block);
                        height=Math.max(height,Math.min(580,block.getHeight()+10));
                    }
                    for(Rule rule:rules) {
                        if(++formatChecks>1000000)break;
                        if(rule.matches(k,value)){colors.put(k,rule.fill);break;}
                    }
                }
                ys[i+1]=ys[i]+height;
            }
            Page p=doc.add(Math.max(xs[nc],X+CW*4)+16,Math.max(460,ys[nr]+48),name);
            for(int i=0;i<nr;i++)for(int j=0;j<nc;j++){
                int k=id(r0+i,c0+j);
                if(pictures.containsKey(k)&&!values.containsKey(k)){
                    p.picture(pictures.get(k),xs[j]+8,ys[i]+6,Math.min(xs[j+1]-xs[j]-16,216),76);
                }
            }
            p.put(canvas->{
                Paint fill=new Paint();
                fill.setColor(0xffe6edf7);
                canvas.drawRect(12,Y-RH,xs[nc],Y,fill);
                canvas.drawRect(12,Y,X,ys[nr],fill);
                canvas.drawText(name,16,29,head);
                for(int c=0;c<nc;c++) canvas.drawText(letter(c0+c),(xs[c]+xs[c+1])/2f-6,Y-10,head);
                Paint edge=new Paint();
                edge.setColor(LINE);edge.setStyle(Paint.Style.STROKE);
                for(int i=0;i<nr;i++) {
                    int y=ys[i];
                    canvas.drawText(Integer.toString(r0+i+1),16,y+21,head);
                    for (int j=0;j<nc;j++) {
                        int k=id(r0+i,c0+j);
                        if (masked!=null && masked.get(i*512+c0+j)) continue;
                        int end=merges.get(k,k),x=xs[j];
                        int w=xs[Math.min(nc,end%16384-c0+1)]-x,h=ys[Math.min(nr,end/16384-r0+1)]-y;
                        if(colors.containsKey(k)){
                            fill.setColor(colors.get(k));canvas.drawRect(x,y,x+w,y+h,fill);
                        }
                        if (canvas.quickReject(x,y,x+w,y+h,Canvas.EdgeType.AA)) continue;
                        canvas.drawRect(x,y,x+w,y+h,edge);
                        String s=values.get(k);
                        if (s!=null) {
                            TextPaint t=i+r0==0?head:ink;
                            StaticLayout block=wrapped.get(k);
                            if(block==null)canvas.drawText(s,x+7,y+21,t);
                            else {
                                int save=canvas.save();
                                canvas.clipRect(x,y,x+w,y+h);canvas.translate(x+7,y+5);
                                block.draw(canvas);canvas.restoreToCount(save);
                            }
                        }
                    }
                }
            });
        }
    }

    private static final class Rule {
        final int start,end,fill;
        final String kind,op,needle,limit;
        Rule(int start,int end,Node n,int fill){
            this.start=start;this.end=end;this.fill=fill;
            kind=n.attr("type");op=n.attr("operator");needle=n.attr("text");
            limit=n.child("formula").value;
        }
        boolean matches(int key,String value) {
            if(key<start||key>end||key%16384<start%16384||key%16384>end%16384)return false;
            if(kind.equals("containsText"))return !needle.isEmpty()&&value.toLowerCase(Locale.ROOT).contains(needle.toLowerCase(Locale.ROOT));
            if(!kind.equals("cellIs")) return false;
            try {
                int cmp=new BigDecimal(value.replaceAll("[,$€¥￥£₹]","")).compareTo(new BigDecimal(limit));
                switch(op){
                    case "lessThan":return cmp<0;
                    case "lessThanOrEqual":return cmp<=0;
                    case "greaterThan":return cmp>0;
                    case "greaterThanOrEqual":return cmp>=0;
                    case "equal":return cmp==0;
                    default:return false;
                }
            }catch(NumberFormatException ignored){return false;}
        }
    }
}
