package.path="readrss.koplugin/?.lua;"..package.path
local Merge=require("readrss/data/merge")
local a={source="A",fetched_at=1}
local b1={source="B",fetched_at=100000}
local b2={source="B",fetched_at=100000}
local saved={source="A",fetched_at=1,saved=true}
local current={source="A",fetched_at=100000}
local list={current,b1,b2,saved,a}
Merge.prune(list,1,1,100000,"A")
assert(#list==4 and list[1]==current and list[2]==b1 and list[3]==b2 and list[4]==saved)
Merge.prune(list,1,1,100000)
assert(#list==3 and list[1]==current and list[2]==b1 and list[3]==saved)
print("PASS: targeted refresh retention does not remove other sources; global and saved behavior preserved")
