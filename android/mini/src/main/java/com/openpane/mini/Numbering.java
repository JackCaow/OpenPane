package com.openpane.mini;

import java.io.IOException;
import java.util.*;
import static com.openpane.mini.PackageReader.*;

/** Per-instance counters, including restarted lists and paragraph levels. */
final class Numbering {
    private final Map<String,Node> styles=new HashMap<>(),instances=new HashMap<>();
    private final Map<String,int[]> counts=new HashMap<>();
    Numbering(PackageReader source)throws IOException{
        String file="word/numbering.xml";
        if(source.exists(file))source.scan(file,"|abstractNum|num|",node->{
            if(node.tag.equals("num"))instances.put(node.attr("numId"),node);
            else styles.put(node.attr("abstractNumId"),node);
        });
    }
    private static Node level(Node parent,String tag,int index){
        for(Node n:parent.children)if(n.tag.equals(tag)&&n.number("ilvl",0)==index)return n;
        return EMPTY;
    }
    String prefix(Node props){
        String id=props.child("numId").attr("val");
        if("0".equals(id)||props==EMPTY)return "";
        Node instance=instances.getOrDefault(id,EMPTY);
        Node style=styles.getOrDefault(instance.child("abstractNumId").attr("val"),EMPTY);
        int depth=Math.max(0,Math.min(8,props.child("ilvl").number("val",0)));
        int[] counters=counts.computeIfAbsent(id,k->new int[9]);
        Arrays.fill(counters,depth+1,9,0);
        StringBuilder indent=new StringBuilder();
        for(int i=0;i<depth;i++)indent.append("      ");
        String mask=level(style,"lvl",depth).child("lvlText").attr("val");
        if(mask.length()>128)mask="";
        for(int i=0;i<=depth;i++){
            Node lvl=level(style,"lvl",i);
            Node override=level(instance,"lvlOverride",i);
            if(override.child("lvl")!=EMPTY)lvl=override.child("lvl");
            if(counters[i]==0)counters[i]=override.child("startOverride").number("val",lvl.child("start").number("val",1));
            else if(i==depth)counters[i]++;
            String fmt=lvl.child("numFmt").attr("val");
            if(i==depth&&fmt.equals("bullet"))mask="•";
            else if(i==depth&&fmt.equals("none"))return indent.toString();
            mask=mask.replace("%"+(i+1),format(counters[i],fmt));
        }
        return indent+(mask.isEmpty()?"•":mask)+"  ";
    }
    private String format(int v,String fmt){
        if(v<=0||v>3999)return Integer.toString(v);
        StringBuilder value=new StringBuilder();
        if(fmt.endsWith("Letter")){
            for(;v>0;v=(v-1)/26)value.insert(0,(char)('A'+(v-1)%26));
        }else if(fmt.endsWith("Roman")){
            int[] units={1000,900,500,400,100,90,50,40,10,9,5,4,1};
            String[] letters={"M","CM","D","CD","C","XC","L","XL","X","IX","V","IV","I"};
            for(int i=0;i<units.length;i++)while(v>=units[i]){value.append(letters[i]);v-=units[i];}
        }else return Integer.toString(v);
        return fmt.startsWith("lower")?value.toString().toLowerCase(Locale.ROOT):value.toString();
    }
}
