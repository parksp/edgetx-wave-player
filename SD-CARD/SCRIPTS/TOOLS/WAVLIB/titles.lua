-- UTF-8-safe title windows and smooth left scrolling. No audio sampling required.
local M={}
local cache,order={},{}
local function glyphs(s)
    local list={};local i=1
    while i<=#s do
        local b=string.byte(s,i)
        local n=b<128 and 1 or (b<224 and 2 or (b<240 and 3 or 4))
        if i+n-1>#s then n=1 end
        list[#list+1]=string.sub(s,i,i+n-1);i=i+n
    end
    return list
end
local function measure(s,font)
    if type(lcd.sizeText)=='function' then
        local ok,width=pcall(lcd.sizeText,s,font)
        if ok and type(width)=='number' and width>0 then return width end
    end
    local scale=font==(MIDSIZE or -1) and 1.5 or 1
    return math.floor((#s>1 and 18 or 9)*scale)
end
function M.frame(s,width,font,now,animate)
    local key=tostring(font)..'|'..tostring(width)..'|'..s
    local item=cache[key]
    if not item then
        item={glyphs=glyphs(s),widths={},total=0,start=now}
        for i,g in ipairs(item.glyphs) do
            local w=measure(g,font);item.widths[i]=w;item.total=item.total+w
        end
        cache[key]=item;order[#order+1]=key
        if #order>16 then cache[order[1]]=nil;table.remove(order,1) end
    end
    if item.total<=width then item.start=now;return s,0,false end
    if not animate then
        item.start=now
        local used,out=0,{}
        for i,g in ipairs(item.glyphs) do
            if used+item.widths[i]>width-measure('.',font)*2 then break end
            out[#out+1]=g;used=used+item.widths[i]
        end
        return table.concat(out)..'..',0,true
    end
    local overflow=item.total-width
    local elapsed=math.max(0,(now-item.start)/100)
    local cycle=2+overflow/30
    local t=elapsed%cycle
    local offset=math.floor(math.max(0,math.min(overflow,(t-1)*30)))
    local i,left=1,offset
    while i<#item.glyphs and left>=item.widths[i] do left=left-item.widths[i];i=i+1 end
    local used,out=-left,{}
    while i<=#item.glyphs and used+item.widths[i]<=width do
        out[#out+1]=item.glyphs[i];used=used+item.widths[i];i=i+1
    end
    return table.concat(out),-left,true
end
return M
