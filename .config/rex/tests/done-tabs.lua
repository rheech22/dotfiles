local done = dofile(arg[1] or '.config/rex/done-tabs.lua')
local h = {blocks={a={session='s',window='a',sequence=1},b={session='s',window='b',sequence=2},c={session='s',window='c',sequence=3}}}
local p = {}
local v = {active_window_id='e', windows={{window_id='e'},{window_id='a'},{window_id='b'},{window_id='c'},{window_id='d'}}}
local function visit(expected)
  local t = done.choose(h,p,v,'s')
  assert((t and t.window) == expected, 'wrong next tab: '..tostring(t and t.window))
  if t then
    for b,n in pairs(t.blocks) do p.seen[b]=n end
    v.active_window_id=t.window
  end
end
visit('c')
h.blocks.d={session='s',window='d',sequence=4}
visit('b');visit('a');visit('d');visit(nil);visit(nil)
h.blocks.b.sequence=5
visit('b');visit(nil)
h.blocks.a.sequence=6
v.windows={{window_id='b'},{window_id='e'}}
visit(nil) -- closed tabs cannot receive focus
h.blocks.e={session='other',window='e',sequence=7}
visit(nil) -- never leave the current session
print('PASS: c-b-a, stable batch, new completion, exhausted queue, repeated work, closed tabs, session isolation')
