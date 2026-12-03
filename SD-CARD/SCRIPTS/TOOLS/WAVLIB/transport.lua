-- WAVE 3.4: native background music; small ownership record on explicit exit.
local M={enabled=false,playing=false,position=0,slot=nil}
local saved,identity,expected,waitUntil,target,stateStorage
function M.setStateStorage(storage) stateStorage=storage end
local function identityNow()
    local info=model.getInfo()
    local id=info.filename
    if type(id)~='string' or id=='' then id=info.name end
    if type(id)~='string' or id=='' then error('Cannot identify the current model') end
    return id
end
local function validName(name)
    return type(name)=='string' and #name<=10 and string.match(name,'^[%w_%-]+%.[wW][aA][vV]$')
end
function M.folder()
    local settings=getGeneralSettings()
    local voice=settings and settings.voice
    if type(voice)~='string' or not string.match(voice,'^[a-z][a-z]$') then error('Cannot read voice language') end
    return '/SOUNDS/'..voice..'/m'
end
function M.source(name)
    if not validName(name) then error('Use a WAV name of up to 6 ASCII characters') end
    return M.folder()..'/'..name
end
local function owned()
    if not M.enabled or identityNow()~=identity then return false end
    local c=model.getCustomFunction(M.slot)
    return c and c.func==FUNC_BACKGND_MUSIC and c.name==expected and c.switch==M.onSwitch
end
local function write(name,active)
    if not owned() then error('Reserved SF changed; check model settings') end
    model.setCustomFunction(M.slot,{switch=M.onSwitch,func=FUNC_BACKGND_MUSIC,
        name=name,active=active,repetition=0})
    expected=name
    local c=model.getCustomFunction(M.slot)
    if not c or c.func~=FUNC_BACKGND_MUSIC or c.name~=name or c.active~=active then
        error('Background SF verification failed')
    end
end
function M.inspect()
    if not model or not model.getInfo or not model.getCustomFunction or not model.setCustomFunction
        or not getSwitchIndex or not getGeneralSettings or not FUNC_BACKGND_MUSIC then
        return nil,'Required background-music APIs unavailable'
    end
    local on=getSwitchIndex('ON')
    if not on or on==0 then return nil,'Cannot resolve ON switch' end
    local free
    for i=0,63 do
        local c=model.getCustomFunction(i)
        if c then
            if c.func==FUNC_BACKGND_MUSIC and c.switch~=0 then
                return nil,'Existing background SF: check model settings first'
            end
            if c.switch==0 and (c.active or 0)==0 and (c.func or 0)==0 then free=i end
        end
    end
    if free==nil then return nil,'No completely empty Special Function slot' end
    M.onSwitch=on;M.candidate=free
    return free
end
function M.reserve()
    if M.enabled then return end
    local slot,err=M.inspect()
    if slot==nil then error(err) end
    identity=identityNow();saved=model.getCustomFunction(slot);M.slot=slot
    expected='m/truth'
    -- Called only after explicit confirmation of this otherwise empty SF.
    model.setCustomFunction(slot,{switch=M.onSwitch,func=FUNC_BACKGND_MUSIC,
        name=expected,active=0,repetition=0})
    M.enabled=true
    if not owned() then M.enabled=false;error('Cannot reserve Special Function') end
end
function M.stop()
    waitUntil=nil;M.playing=false;M.starting=false;M.position=0;M.detached=false;M.finished=false
    if M.enabled then write(expected,0) end
end
function M.play(name,seconds)
    if not M.enabled then error('Approve empty-SF setup first') end
    local path=M.source(name)
    if not fstat(path) then error('Missing '..path) end
    if type(seconds)~='number' or seconds<=0 then error('Invalid WAV duration') end
    M.stop()
    target={file='m/'..string.sub(name,1,-5),seconds=seconds,name=name}
    -- Native BGM must observe disabled before reactivation, including same track.
    waitUntil=getTime()+15
    M.starting=true
end
function M.tick()
    if M.enabled and not owned() then waitUntil=nil;M.playing=false;error('Model/SF changed; exit and check setup') end
    if waitUntil and getTime()>=waitUntil then
        write(target.file,1)
        M.startTick=getTime();M.total=target.seconds;M.track=target.name
        M.playing=true;M.starting=false;waitUntil=nil
    end
    if M.playing then
        M.position=math.min(M.total,(getTime()-M.startTick)/100)
        if M.position>=M.total then M.stop();M.finished=true end
    end
end
function M.close()
    if not M.enabled then return end
    M.stop()
    if owned() then
        model.setCustomFunction(M.slot,saved)
        if stateStorage then stateStorage.erase(identity,M.slot) end
    end
    M.enabled=false
end
function M.keepPlaying()
    if not M.playing or not owned() then error('Wait for music to start first') end
    if not stateStorage then error('Background-state support unavailable') end
    stateStorage.save(identity,M.slot,expected,M.total,M.startTick,saved)
    M.detached=true
end
function M.resume()
    if M.enabled or not stateStorage then return false end
    local id=identityNow()
    local record,err=stateStorage.load(id)
    if not record then return false,err end
    local c=model.getCustomFunction(record.slot)
    local on=getSwitchIndex('ON')
    if not c or c.func~=FUNC_BACKGND_MUSIC or c.name~=record.name or c.switch~=on then
        return false,'Saved background SF changed; it was not overwritten'
    end
    identity=id;M.slot=record.slot;M.onSwitch=on;expected=record.name;saved=record.saved
    M.enabled=true;M.detached=false;M.total=record.seconds
    M.track=string.sub(expected,3)..'.wav';M.playing=c.active==1
    local elapsed=getTime()>=record.startTick and ((getTime()-record.startTick)/100)%M.total or 0
    M.startTick=getTime()-math.floor(elapsed*100);M.position=M.playing and elapsed or 0
    return true
end
-- Native Lua state closure (e.g. long EXIT) also runs table finalizers.
-- Best effort, not protection against firmware failure or power loss.
M.guard=setmetatable({}, {__gc=function()
    if not M.detached then
        if M.playing then
            local ok=pcall(M.keepPlaying)
            if not ok then pcall(M.close) end
        else pcall(M.close) end
    end
end})
return M
