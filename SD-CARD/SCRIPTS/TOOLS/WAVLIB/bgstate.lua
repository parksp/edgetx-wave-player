-- Small, non-executable per-model record for explicitly retained background music.
local M={}
local root='/SCRIPTS/TOOLS/WAVLIB/'
local function hex(s)
    local out={};for i=1,#s do out[i]=string.format('%02x',string.byte(s,i)) end
    return table.concat(out)
end
local function unhex(s)
    if #s%2~=0 or string.find(s,'[^0-9a-f]') then return nil end
    return string.gsub(s,'..',function(pair) return string.char(tonumber(pair,16)) end)
end
function M.path(identity)
    local a,b=1,7
    for i=1,#identity do
        local c=string.byte(identity,i);a=(a*31+c)%65521;b=(b*37+c)%65521
    end
    return root..string.format('bg%04x%04x.dat',a,b)
end
function M.load(identity)
    local path=M.path(identity)
    local f=io.open(path,'r');if not f then return nil end
    local ok,text=pcall(io.read,f,1024);pcall(io.close,f)
    if not ok or type(text)~='string' or #text>=1024 then return nil,'Invalid background record' end
    local fields={};for line in string.gmatch(text,'([^\n]*)\n') do fields[#fields+1]=line end
    if #fields~=10 or fields[1]~='WAVEBG1' or unhex(fields[2])~=identity then return nil,'Background record conflict' end
    local slot,seconds,startTick=tonumber(fields[3]),tonumber(fields[5]),tonumber(fields[6])
    if not slot or slot%1~=0 or slot<0 or slot>63 or #fields[4]>8
        or not string.match(fields[4],'^m/[%w_%-]+$') or not seconds or seconds~=seconds
        or seconds<=0 or seconds>86400 or not startTick or startTick%1~=0 then
        return nil,'Invalid background record values'
    end
    local saved={switch=0,func=0,active=0}
    for i,key in ipairs({'value','mode','param','repetition'}) do
        local value=tonumber(fields[i+6])
        if not value or value%1~=0 or math.abs(value)>65535 then return nil,'Invalid saved SF values' end
        saved[key]=value
    end
    return {slot=slot,name=fields[4],seconds=seconds,startTick=startTick,saved=saved}
end
function M.save(identity,slot,name,seconds,startTick,saved)
    local path=M.path(identity)
    if fstat(path) then
        local existing,err=M.load(identity)
        if not existing then error(err or 'Unknown background record; not overwritten') end
    end
    local text=table.concat({'WAVEBG1',hex(identity),tostring(slot),name,
        string.format('%.6f',seconds),string.format('%.0f',startTick),
        tostring(saved.value or 0),tostring(saved.mode or 0),tostring(saved.param or 0),
        tostring(saved.repetition or 0)},'\n')..'\n'
    local f=io.open(path,'w');if not f then error('Cannot save background state') end
    local ok,written=pcall(io.write,f,text);local closed=pcall(io.close,f)
    if not ok or not written or not closed then error('Background state write failed') end
    local record,err=M.load(identity)
    if not record or record.slot~=slot or record.name~=name then error(err or 'Background state check failed') end
end
function M.erase(identity,slot)
    local record=M.load(identity)
    if record and record.slot==slot and type(del)=='function' then return del(M.path(identity))==0 end
    return false
end
return M
