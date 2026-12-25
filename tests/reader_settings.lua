package.path="readrss.koplugin/?.lua;"..package.path
local saved={font_size=23,line_spacing=16,font_file="test.ttf"}
package.preload["datastorage"]=function() return {getDataDir=function()return "/tmp/readrss-settings-test" end} end
package.preload["libs/libkoreader-lfs"]=function() return {mkdir=function()end} end
package.preload["readrss/data/opml"]=function() return {} end
package.preload["luasettings"]=function() return {open=function()
  return {readSetting=function(_,k)if k=="reader_settings" then return saved end end,
          saveSetting=function(self,k,v)if k=="reader_settings" then saved=v end;return self end,
          flush=function()end}
end}end
local C=require("readrss/data/config")
local s=C.getReaderSettings()
assert(s.font_size==23 and s.title_font_size==26 and s.line_spacing==16 and s.font_file=="test.ttf")
s.title_font_size=18;C.saveReaderSettings(s);s=C.getReaderSettings()
assert(s.font_size==23 and s.title_font_size==18 and s.line_spacing==16)
s.font_size=30;C.saveReaderSettings(s);s=C.getReaderSettings()
assert(s.title_font_size==18 and s.font_size==30)
saved.title_font_size="bad";assert(C.getReaderSettings().title_font_size==26)
print("PASS legacy configuration, independent title/body persistence, invalid title fallback")
