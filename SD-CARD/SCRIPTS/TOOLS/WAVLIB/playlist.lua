-- Display full original titles while retaining native-compatible audio names.
local transport=...
local M={}
local function title(name)
    local f=io.open(transport.folder()..'/'..string.sub(name,1,-5)..'.wpm','r')
    if not f then return string.sub(name,1,-5) end
    local ok,s=pcall(io.read,f,1024);pcall(io.close,f)
    if ok and type(s)=='string' then
        local result=string.match(s,'^WAVE4\n[^\n]+\n([^\n]+)\n$')
        if result then return result end
    end
    return string.sub(name,1,-5)
end
function M.list()
    local tracks={}
    local folder=transport.folder()
    local iterator=dir(folder)
    if type(iterator)~='function' then return tracks end
    for name in iterator do
        if type(name)=='string' and #name<=10 and string.match(name,'^[%w_%-]+%.[wW][aA][vV]$') then
            local info=fstat(folder..'/'..name)
            if info and bit32.band(info.attrib,16)==0 then
                tracks[#tracks+1]={name=name,title=title(name)}
                if #tracks==100 then break end
            end
        end
    end
    table.sort(tracks,function(a,b) return a.title<b.title end)
    return tracks
end
return M
