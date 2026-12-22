/// How much a build's frame statistics hold; `off` compiles them out.
pub const StatsLevel = enum(u32) { off = 0, basic = 1, detailed = 2, _ };
