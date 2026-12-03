-- WAVE Player 3.5. TX voltage and native music retained on EXIT.
local transport=assert(loadScript('/SCRIPTS/TOOLS/WAVLIB/transport.lua'))()
local bgstate=assert(loadScript('/SCRIPTS/TOOLS/WAVLIB/bgstate.lua'))()
transport.setStateStorage(bgstate)
local titleView=assert(loadScript('/SCRIPTS/TOOLS/WAVLIB/titles.lua'))()
local playlist=assert(loadScript('/SCRIPTS/TOOLS/WAVLIB/playlist.lua'))(transport)
local function attempt(fn)
    local ok,err=pcall(fn)
    if not ok then pcall(transport.stop);return tostring(err) end
end
local tracks,selected,top={},1,1
local active,started,dialog,pending
local autoNext=false
local autoPath="/SCRIPTS/TOOLS/WAVLIB/auto.dat"
local message='Select a track. PLAY to start. STOP to stop.'
local floor=math.floor
local sw,sh=(LCD_W or 800)/800,(LCD_H or 480)/480
local function X(v) return floor(v*sw+0.5) end
local function Y(v) return floor(v*sh+0.5) end
local function rgb(r,g,b) return lcd.RGB(r,g,b) end
local C={bg=rgb(11,18,32),panel=rgb(19,30,49),tile=rgb(25,40,61),
    line=rgb(39,58,79),white=rgb(235,244,250),muted=rgb(142,164,187),
    teal=rgb(61,226,192),ink=rgb(6,37,35),orange=rgb(255,182,105)}
local small=SMLSIZE or 0
local medium=MIDSIZE or 0
local function rect(x,y,w,h,c) lcd.drawFilledRectangle(X(x),Y(y),X(w),Y(h),c) end
local function txt(x,y,s,c,font) lcd.drawText(X(x),Y(y),tostring(s),c+(font or 0)) end
local function circle(x,y,r,c) lcd.drawFilledCircle(X(x),Y(y),X(r),c) end
local function clip(s,n) if #s>n then return string.sub(s,1,n-2)..'..' end return s end
local function time(s) s=floor(s or 0);return string.format('%02d:%02d',floor(s/60),s%60) end
local function u16(s,p) local a,b=string.byte(s,p,p+1);return a+b*256 end
local function u32(s,p)
    local a,b,c,d=string.byte(s,p,p+3)
    return a+b*256+c*65536+d*16777216
end
local function metadata(track)
    local f=io.open(transport.source(track.name),'r')
    if not f then error('Cannot open WAV') end
    local ok,result=pcall(function()
        local h=io.read(f,12)
        if not h or #h~=12 or string.sub(h,1,4)~='RIFF' or string.sub(h,9,12)~='WAVE' then
            error('Not a RIFF WAV file')
        end
        local offset,format,byteRate=12,false,nil
        for i=1,32 do
            local ch=io.read(f,8)
            if not ch or #ch~=8 then error('WAV header is incomplete') end
            local kind,size=string.sub(ch,1,4),u32(ch,5)
            offset=offset+8
            if kind=='fmt ' then
                if size<16 or size>256 then error('Unsupported WAV format') end
                local fmt=io.read(f,16)
                if not fmt or #fmt~=16 then error('WAV format is incomplete') end
                local rate=u32(fmt,5)
                if u16(fmt,1)~=1 then error('Convert to uncompressed PCM WAV') end
                if u16(fmt,3)~=1 then error('Convert stereo/multichannel WAV to mono') end
                if u16(fmt,15)~=16 then error('Convert WAV to 16-bit PCM (8-bit not enabled)') end
                if rate~=8000 and rate~=16000 and rate~=32000 then
                    error('Convert WAV to 8, 16 or 32kHz')
                end
                if u32(fmt,9)~=rate*2 or u16(fmt,13)~=2 then error('Invalid PCM WAV byte rate/alignment') end
                byteRate=rate*2;track.rate=rate
                format=true
            elseif kind=='data' then
                if not format or size<=0 or size%2~=0 then error('Invalid WAV data') end
                if fstat then
                    local info=fstat(transport.source(track.name))
                    if not info or offset+size>info.size then error('WAV file is truncated') end
                end
                return size/byteRate
            end
            offset=offset+size+size%2
            if offset>65536 then error('WAV metadata is too large') end
            if io.seek(f,offset)~=0 then error('SD seek failed') end
        end
        error('WAV data chunk not found')
    end)
    io.close(f)
    if ok then track.seconds=result;track.valid=true else track.valid=false;track.error=tostring(result) end
end
local function move(n)
    if #tracks==0 then return end
    selected=math.max(1,math.min(#tracks,selected+n))
    if selected<top then top=selected end
    if selected>top+4 then top=selected-4 end
end
local function startTrack(index)
    local t=tracks[index]
    if not t then return end
    if t.valid==nil then metadata(t) end
    if not t.valid then message=clip(t.error or 'Unsupported WAV',85);return end
    local err=attempt(function() transport.play(t.name,t.seconds) end)
    if err then message=clip(err,85);return end
    active=index;started=getTime()
    message='Starting background music...'
end
local function requestPlay()
    if not tracks[selected] then return end
    if not transport.enabled then
        local slot,err=transport.inspect()
        if slot==nil then message=clip(err,85);return end
        dialog='setup';pending=selected
    else startTrack(selected) end
end
local function stop()
    local err=attempt(transport.close)
    active=nil;started=nil
    message=err and clip(err,85) or 'Stopped. PLAY restarts the selected track.'
end
local function confirm()
    if dialog=='setup' then
        local err=attempt(transport.reserve)
        dialog=nil
        if err then message=clip(err,85) else startTrack(pending) end
    else dialog=nil end
end
local function button(x,y,w,label,fill,ink)
    rect(x,y,w,46,fill);txt(x+16,y+13,label,ink)
end
local function scrollingTitle(x,y,width,text,color,font,animate,background,height)
    local visible,offset=titleView.frame(text,X(width),font or 0,getTime(),animate)
    lcd.drawText(X(x)+offset,Y(y),visible,color+(font or 0))
    if offset<0 then lcd.drawFilledRectangle(X(x)+offset,Y(y),-offset,Y(height),background) end
end
local batteryLevel,batteryLow
local batteryText,batteryChecked='TX --.-- V',nil
local function drawBattery()
    local now=getTime()
    if not batteryChecked or now<batteryChecked or now-batteryChecked>=100 then
        batteryChecked=now
        local ok,value=pcall(function() return getValue('tx-voltage') end)
        local valid=ok and type(value)=='number' and value==value and value>0 and value<100
        batteryText=valid and string.format('TX %.2f V',value) or 'TX --.-- V'
        batteryLevel=nil;batteryLow=false
        local settingsOK,settings=pcall(getGeneralSettings)
        if valid and settingsOK and type(settings)=='table' then
            local low,high,warn=settings.battMin,settings.battMax,settings.battWarn
            if type(low)=='number' and type(high)=='number' and low>0 and high>low and high<100 then
                batteryLevel=math.max(0,math.min(1,(value-low)/(high-low)))
                batteryLow=batteryLevel<=0.2 or (type(warn)=='number' and value<=warn)
            end
        end
    end
    -- Approximate voltage-based fill using the radio's configured battery range.
    local batteryColor=batteryLevel and (batteryLow and C.orange or C.teal) or C.muted
    rect(594,27,28,16,batteryColor);rect(596,29,24,12,C.bg);rect(622,32,3,6,batteryColor)
    if batteryLevel then
        local width=floor(24*batteryLevel+0.5)
        if width>0 then rect(596,29,width,12,batteryColor) end
    end
    txt(636,24,batteryText,C.white,small)
    txt(589,51,'PCM / MONO / 8-32 kHz',C.teal,small)
end
local function loadAutoNext()
    local f=io.open(autoPath,'r')
    if not f then return end
    local ok,text=pcall(io.read,f,32);pcall(io.close,f)
    autoNext=ok and text=='WAVEAUTO1\nON\n'
end
local function toggleAutoNext()
    autoNext=not autoNext
    local ok=pcall(function()
        local f=io.open(autoPath,'w')
        if not f then error('Cannot save AUTO NEXT') end
        local written,result=pcall(io.write,f,'WAVEAUTO1\n'..(autoNext and 'ON' or 'OFF')..'\n')
        local closed=pcall(io.close,f)
        if not written or not result or not closed then error('Cannot save AUTO NEXT') end
    end)
    message=(autoNext and 'AUTO NEXT ON: next track, then repeat library.' or 'AUTO NEXT OFF: stop at track end.')
        ..(ok and '' or ' Setting not saved.')
end
local function draw()
    rect(0,0,800,480,C.bg)
    rect(24,27,5,31,C.teal)
    txt(42,23,'WAVE',C.white,medium)
    txt(166,34,'RADIO MUSIC PLAYER',C.muted,small)
    drawBattery()
    rect(24,79,752,1,C.line)
    rect(24,99,276,306,C.panel)
    txt(42,114,'YOUR LIBRARY',C.muted,small)
    txt(238,114,string.format('%02d',#tracks),C.teal,small)
    for row=0,4 do
        local i=top+row
        local t=tracks[i]
        if t then
            local y=147+row*48
            if i==selected then rect(34,y,256,43,C.tile);rect(34,y,3,43,C.teal) end
            scrollingTitle(82,y+10,184,t.title,i==selected and C.white or C.muted,0,(transport.playing and active==i) or i==selected,i==selected and C.tile or C.panel,31)
            txt(46,y+13,string.format('%02d',i),i==selected and C.teal or C.muted,small)
            if active==i then rect(272,y+17,5,11,C.teal) end
        end
    end
    if #tracks==0 then
        txt(42,172,'No WAV files yet',C.white)
        txt(42,205,'Add short WAVs in SOUNDS/xx/m',C.muted,small)
    end
    rect(316,99,460,306,C.panel)
    local t=tracks[active or selected]
    txt(340,115,transport.playing and 'BACKGROUND MUSIC' or 'READY TO PLAY',C.teal,small)
    rect(584,107,168,29,autoNext and C.teal or C.tile)
    txt(592,114,autoNext and 'AUTO NEXT: ON' or 'AUTO NEXT: OFF',autoNext and C.ink or C.muted,small)
    scrollingTitle(501,153,251,t and t.title or 'Your music',C.white,medium,t~=nil,C.panel,42)
    -- Stylised record artwork, not an audio waveform/meter.
    circle(411,211,63,C.tile)
    for _,r in ipairs({56,48,40,32}) do lcd.drawCircle(X(411),Y(211),X(r),C.line) end
    circle(411,211,23,C.teal);circle(411,211,7,C.ink)
    txt(502,198,'WAV / 16-bit PCM',C.muted,small)
    txt(502,226,'BACKGROUND LEVEL',C.muted,small)
    
    txt(502,252,'Radio settings: background volume',C.muted,small)
    local seconds=t and t.seconds or 0
    local elapsed=transport.position or 0
    elapsed=math.min(elapsed,seconds)
    rect(340,291,412,4,C.line)
    if seconds>0 and elapsed>0 then rect(340,291,math.max(1,floor(412*elapsed/seconds)),4,C.teal) end
    txt(340,306,time(elapsed),C.white,small)
    txt(492,306,'ESTIMATED',C.muted,small)
    txt(708,306,time(seconds),C.muted,small)
    button(340,347,64,'<',C.tile,C.white)
    button(414,347,168,'PLAY',C.teal,C.ink)
    button(592,347,64,'>',C.tile,C.white)
    button(666,347,86,'STOP',C.tile,C.orange)
    txt(24,425,clip(message,88),C.white,small)
    txt(24,456,'DIAL Select   ENTER Play   MENU Stop   EXIT Keep music',C.muted,small)
    if dialog then
        rect(142,132,516,210,C.bg);rect(142,132,516,4,C.orange)
        txt(168,155,'USE EMPTY SF'..tostring((transport.candidate or 0)+1)..' FOR MUSIC?',C.white,medium)
        txt(168,203,'Temporarily changes one empty model Special Function.',C.orange)
        txt(168,232,'EXIT keeps music. Reopen and STOP to restore slot.',C.muted)
        button(168,278,175,'BACK',C.tile,C.white)
        button(386,278,242,'ALLOW + PLAY',C.orange,C.ink)
    end
end
local function init()
    pcall(loadAutoNext)
    local ok,result=pcall(playlist.list)
    tracks=ok and result or {};selected=1;top=1
    if not ok then message=clip(tostring(result),90)
    elseif #tracks==0 then message='Put WAVs in '..transport.folder() end
    local resumed,err=transport.resume()
    if resumed then
        for i,t in ipairs(tracks) do
            if t.name==transport.track then active=i;selected=i;top=math.max(1,i-4);break end
        end
        message='Background music connected. STOP to stop and release SF.'
    elseif err then message=clip(err,85) end
end
local function run(event,touch)
    if event==EVT_VIRTUAL_EXIT then
        local err
        if transport.starting then
            message='Music is starting. Please press EXIT again shortly.'
        else
            err=attempt(transport.playing and transport.keepPlaying or transport.close)
            if err then message=clip(err,85) else return 2 end
        end
    elseif dialog then
        if event==EVT_VIRTUAL_ENTER then confirm()
        elseif EVT_TOUCH_TAP and event==EVT_TOUCH_TAP and touch then
            local x,y=touch.x/sw,touch.y/sh
            if y>=278 and y<=324 then
                if x>=168 and x<=343 then dialog=nil elseif x>=386 and x<=628 then confirm() end
            end
        end
    elseif event==EVT_VIRTUAL_NEXT then move(1)
    elseif event==EVT_VIRTUAL_PREV then move(-1)
    elseif EVT_VIRTUAL_MENU and event==EVT_VIRTUAL_MENU then stop()
    elseif event==EVT_VIRTUAL_ENTER then requestPlay()
    elseif EVT_TOUCH_TAP and event==EVT_TOUCH_TAP and touch then
        local x,y=touch.x/sw,touch.y/sh
        if x>=584 and x<=752 and y>=107 and y<=136 then
            toggleAutoNext()
        elseif x>=34 and x<=290 and y>=147 and y<387 then
            local index=top+floor((y-147)/48)
            if tracks[index] then selected=index end
        elseif y>=347 and y<=393 then
            if x>=340 and x<=404 then move(-1)
            elseif x>=414 and x<=582 then requestPlay()
            elseif x>=592 and x<=656 then move(1)
            elseif x>=666 and x<=752 then stop() end
        end
    end
    local t=tracks[selected]
    if t and t.valid==nil then
        local ok,err=pcall(metadata,t)
        if not ok then t.valid=false;t.error=tostring(err) end
        if not t.valid then message=clip(t.error or 'Unsupported WAV',85) end
    end
    local ending=active
    local err=attempt(transport.tick)
    if err then message=clip(err,85);active=nil
    elseif transport.finished then
        transport.finished=false
        if autoNext and ending and #tracks>0 then
            selected=ending%#tracks+1
            if selected<top or selected>top+4 then top=math.max(1,selected-4) end
            local ok,nextError=pcall(startTrack,selected)
            if not ok then stop();message=clip(tostring(nextError),85) end
        end
    end
    if not transport.playing and not transport.starting then active=nil;started=nil end
    draw()
    return 0
end
return {init=init,run=run}
