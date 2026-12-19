extends RefCounted

# id, display name, starting position, body length, speed, beat frequency, tail excursion
const ENTRIES := [
	["mandarin", "青蛙鱼", Vector3(-.12,.34,.43), .20,.135,7.2,.065],
	["bannerfish", "长鳍马夫鱼", Vector3(.06,.86,.37), .23,.18,4.8,.068],
	["puffer", "黄金娃娃", Vector3(-.72,.54,.36), .155,.145,10.2,.036],
	["cardinal", "邦盖天竺鲷", Vector3(.71,.80,.34), .195,.14,5.4,.056],
	["gramma", "皇家草莓", Vector3(.45,.48,.42), .185,.24,8.4,.085],
]

static func model(id: String) -> PackedScene:
	return load("res://assets/models/detail_%s.glb" % id) as PackedScene
