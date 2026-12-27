package com.openpane.mini;

import android.app.Instrumentation;
import android.os.Bundle;
import android.graphics.*;
import java.io.*;
import java.util.*;

/** Run only in the test APK. Fixtures live in its own external files directory. */
public class MiniSmoke extends Instrumentation {
    private static final class GridCanvas extends Canvas {
        final Map<String,String> cells=new HashMap<>();
        GridCanvas(Bitmap bitmap) {super(bitmap);}
        @Override public void drawText(String value,float x,float y,Paint paint) {
            if (x>=73 && y>=97) cells.put(Math.round((y-97)/32)+":"+Math.round((x-73)/140), value);
            super.drawText(value,x,y,paint);
        }
        void verify(int page) {
            String[][] expected = page==0 ? new String[][]{
                {"观察物资领用清单",null,null,null},{"物品","数量","单价","金额"},
                {"记录本","12","8.50","102.00"},{"铅笔","24","2.00","48.00"},
                {"放大镜","6","35.00","210.00"},{"标签纸","10","3.60","36.00"},
                {"防水袋","8","12.50","100.00"},{"合计",null,null,"496.00"}
            } : new String[][]{
                {"项目","比例","结果","备注"},{"已复核","22.5%","通过","22.5%"},
                {"公式","[未缓存]","未缓存",null}
            };
            for (int r=0;r<expected.length;r++) for (int c=0;c<4;c++) {
                String cell=r+":"+c;
                if (!Objects.equals(expected[r][c],cells.get(cell))) throw new AssertionError("cell "+cell);
            }
        }
    }

    /** Optional public regression corpus. Original documents stay outside the SDK and APK. */
    private static final class ContentCanvas extends Canvas {
        final List<String> strings=new ArrayList<>();
        int bitmaps;
        ContentCanvas(Bitmap target){super(target);}
        @Override public void drawText(String value,float x,float y,Paint p){
            strings.add(value);
            super.drawText(value,x,y,p);
        }
        @Override public void drawBitmap(Bitmap bitmap,Rect src,RectF dst,Paint p){
            bitmaps++;
            super.drawBitmap(bitmap,src,dst,p);
        }
        void verify(String file,int index,Bitmap bitmap){
            if(file.equals("ConditionalFormattingSamples.xlsx") && index==1 &&
                    Collections.frequency(strings,"$17.40")<2) throw new AssertionError("currency cache");
            if(file.equals("VariousPictures.docx") && index==0 && bitmaps!=5)
                throw new AssertionError("embedded vector art "+bitmaps);
            if(file.equals("57893-many-merges.xlsx") && index==1249 && !strings.contains("50000"))
                throw new AssertionError("missing last row");
            if(file.equals("ExcelPivotTableSample.xlsx") && index==1 &&
                    !strings.subList(Math.max(0,strings.size()-3),strings.size()).equals(Arrays.asList("1","3","4")))
                throw new AssertionError("pivot totals");
            if((file.equals("WithThreeCharts.xlsx") && index>0)||file.equals("bar-chart.pptx")||
                    file.equals("SmartArt.pptx")||file.equals("table-with-theme.pptx")){
                int colored=0;
                for(int y=0;y<bitmap.getHeight();y+=3)for(int x=0;x<bitmap.getWidth();x+=3){
                    int rgb=bitmap.getPixel(x,y);
                    if(Math.abs(Color.blue(rgb)-Color.red(rgb))>65)colored++;
                }
                if(colored<100)throw new AssertionError("no chart or graphic on "+index);
            }
        }
    }

    @Override public void onCreate(Bundle args) { super.onCreate(args);start(); }
    @Override public void onStart() {
        Bundle result=new Bundle();
        int failed=0, ran=0;
        File root=getContext().getExternalFilesDir(null);
        for (File f:Objects.requireNonNull(root.listFiles())) {
            if (!MiniDocument.supports(f.getName())) continue;
            ran++;
            long start=System.currentTimeMillis();
            String key=f.getName();
            try (MiniDocument doc=MiniDocument.open(f)) {
                if (key.startsWith("reject-")) throw new AssertionError("expected refusal");
                int count=doc.getPageCount();
                if (count==0) throw new AssertionError();
                if(key.equals("57893-many-merges.xlsx")&&count!=1250)throw new AssertionError("large grid");
                if(key.endsWith("HowWeRefactor.pptx")&&count!=28)throw new AssertionError("complex slide");
                if(key.equals("WithThreeCharts.xlsx")&&count!=3)throw new AssertionError("chart sheet count");
                if(key.equals("PageSpecificHeadFoot.docx")&&count!=2)throw new AssertionError("page breaks");
                if (key.equals("Mini.xlsx") && (count!=2 || !doc.getSection(1).equals("复核"))) throw new AssertionError("worksheet order");
                if (key.equals("Mini.pptx") && count!=2) throw new AssertionError("slide order");
                if (key.equals("Mini.docx") && count!=2) throw new AssertionError("page break");
                if (key.startsWith("NASA-") && count!=25) throw new AssertionError("slide count "+count);
                for (int i=0;i<count;i++) {
                    int w=720,h=(int)(w*(float)doc.getHeight(i)/doc.getWidth(i));
                    Bitmap b=Bitmap.createBitmap(w,h,Bitmap.Config.ARGB_8888);
                    b.eraseColor(Color.WHITE);
                    Canvas c=key.equals("Mini.xlsx")?new GridCanvas(b):new ContentCanvas(b);
                    float scale=(float)w/doc.getWidth(i);
                    c.scale(scale,scale);
                    doc.drawPage(i,c);
                    if (c instanceof GridCanvas) ((GridCanvas)c).verify(i);
                    else ((ContentCanvas)c).verify(key,i,b);
                    if (i==0 || i==count-1) {
                        if (key.startsWith("Mini.")) {
                            int ink=0;
                            for (int y=0;y<h;y+=3) for (int x=0;x<w;x+=3) if(b.getPixel(x,y)!=Color.WHITE) ink++;
                            if (ink<100) throw new AssertionError("empty page");
                        }
                        try(FileOutputStream out=new FileOutputStream(new File(root,key+"-"+i+".png"))) {
                            b.compress(Bitmap.CompressFormat.PNG,100,out);
                        }
                    }
                    b.recycle();
                }
                result.putString(key,"PASS pages="+count+" ms="+(System.currentTimeMillis()-start));
            } catch (Throwable e) {
                if (key.startsWith("reject-") && e instanceof IOException) result.putString(key,"PASS rejected");
                else {
                    failed++;
                    result.putString(key,android.util.Log.getStackTraceString(e).substring(0,Math.min(680,android.util.Log.getStackTraceString(e).length())));
                }
            }
        }
        result.putString("summary","files="+ran+" failures="+failed);
        finish(failed==0 && ran>0 ? -1:0,result);
    }
}
