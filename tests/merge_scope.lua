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

local before={source="A",fetched_at=1,link="a",content="old"}
local failed={source="B",fetched_at=1,link="b",content="old"}
local other={source="C",fetched_at=1,link="c",content="old"}
local fresh={source="A",fetched_at=100000,link="new"}
local scope={fresh,failed,other,before}
Merge.prune(scope,1,1,100000,{A=true})
assert(#scope==3 and scope[2]==failed and scope[3]==other)
failed._body_pin=true
Merge.feed(scope,{{source="B",link="b",content="much longer text"}},{},100000)
assert(failed.content=="old")
failed._body_pin=nil
Merge.feed(scope,{{source="B",link="b",content="much longer text"}},{},100000)
assert(failed.content=="much longer text")
print("PASS: successful feed set preserves failed/unrelated caches and pinned reading body")
