extends RefCounted

const MELEE_PER_SPAWN := 6
const RANGED_PER_SPAWN := 3

const MODELS := {
	20033: "dark_horror",
	20040: "wererat",
	20047: "wererat",
	20345: "dark_horror",
	20351: "dre_vanul",
	20353: "dre_vanul",
	20371: "dark_horror",
	20372: "orc_fighter",
	20373: "orc_fighter",
	20463: "skeleton_archer",
	20464: "skeleton",
	20504: "skeleton",
}

const REGIONS := [
	[[20351], [20353]],
	[[20040, 20351, 20047], [20033]],
	[[20464, 20345, 20504, 20371, 20033], [20463]],
	[[20372, 20464, 20373, 20504], [20463]],
]


static func template(region: int, spawner: int, slot: int, ranged: bool) -> int:
	var pool: Array = REGIONS[region][int(ranged)]
	return pool[(spawner * 2 + slot) % pool.size()]
