class_name GPFoodCatalog
extends RefCounted
## Static data for the four space-food types (docs §4.4 prop scenes by Interior).

const FOOD_TUBE := &"food_tube"
const FOOD_RATION := &"food_ration"
const FOOD_BAR := &"food_bar"
const FOOD_JUICE := &"food_juice"

const IDS: Array[StringName] = [&"food_tube", &"food_ration", &"food_bar", &"food_juice"]

const DATA: Dictionary = {
	&"food_tube": {
		"scene": "res://scenes/props/food/food_tube.tscn",
		"name": "паста «Борщ»",
		"verb": "Съесть",
		"hunger": 25.0,
		"energy": 0.0,
		"drink": false,
	},
	&"food_ration": {
		"scene": "res://scenes/props/food/food_ration.tscn",
		"name": "рацион «Союз»",
		"verb": "Съесть",
		"hunger": 40.0,
		"energy": 0.0,
		"drink": false,
	},
	&"food_bar": {
		"scene": "res://scenes/props/food/food_bar.tscn",
		"name": "энергетический батончик",
		"verb": "Съесть",
		"hunger": 20.0,
		"energy": 0.0,
		"drink": false,
	},
	&"food_juice": {
		"scene": "res://scenes/props/food/food_juice.tscn",
		"name": "сок «Яблочный»",
		"verb": "Выпить",
		"hunger": 15.0,
		"energy": 10.0,
		"drink": true,
	},
}


static func get_info(id: StringName) -> Dictionary:
	return DATA.get(id, DATA[FOOD_BAR])


static func get_hunger(id: StringName) -> float:
	return float(get_info(id)["hunger"])


static func get_energy(id: StringName) -> float:
	return float(get_info(id)["energy"])


static func is_drink(id: StringName) -> bool:
	return bool(get_info(id)["drink"])


## «Съесть: паста «Борщ» (+25)»
static func get_prompt(id: StringName) -> String:
	var info := get_info(id)
	return "%s: %s (+%d)" % [info["verb"], info["name"], int(info["hunger"])]


## Instantiates the Interior prop scene, or a procedural fallback with the same
## API (MouthPoint marker + set_bites()).
static func instantiate_visual(id: StringName) -> Node3D:
	var path := String(get_info(id)["scene"])
	if ResourceLoader.exists(path):
		var packed := load(path) as PackedScene
		if packed:
			var inst := packed.instantiate() as Node3D
			if inst:
				return inst
	var fb := GPFallbackFood.new()
	fb.food_id = id
	return fb


static func random_id(rng: RandomNumberGenerator = null) -> StringName:
	var i := rng.randi_range(0, IDS.size() - 1) if rng else randi_range(0, IDS.size() - 1)
	return IDS[i]
