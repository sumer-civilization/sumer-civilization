extends RefCounted
## Read-only access to data/region.json: rival city-states, expedition destinations, Clay
## Contract kinds, story reactions and the tuning of the regional layer. Indexes are built
## once per loaded table (and rebuilt when ContentDB reloads it).

const ContentDB := preload("res://scripts/sim/content_db.gd")

const TABLE := "region"

static var _source: Variant = null
static var _index: Dictionary = {}


static func table() -> Dictionary:
	var data: Variant = ContentDB.table(TABLE)
	return data if data is Dictionary else {}


## One block of "settings" ("relation", "raids", "expeditions", "weir").
static func settings(section: String) -> Dictionary:
	return table().get("settings", {}).get(section, {})


## The player's own city on the regional map: { name, map_pos: [x, y] }.
static func home() -> Dictionary:
	return table().get("home", {"name": "Your city", "map_pos": [0.5, 0.5]})


## Drawing hints for the illustrated map: polylines (euphrates, tigris, gulf, zagros), labels.
static func map_layout() -> Dictionary:
	return table().get("map", {})


static func cities() -> Array:
	return table().get("cities", [])


static func city(city_id: String) -> Dictionary:
	return _ensure()["cities"].get(city_id, {})


static func city_ids() -> Array[String]:
	var out: Array[String] = []
	for def: Dictionary in cities():
		out.append(String(def["id"]))
	return out


static func city_name(city_id: String) -> String:
	return String(city(city_id).get("name", city_id.capitalize()))


## A temperament weight of a city ("water", "greed", "respect", "aggression"); 1.0 if unset.
static func temperament(city_id: String, key: String) -> float:
	return float(city(city_id).get("temperament", {}).get(key, 1.0))


## City ids a selector stands for: a city id, "all", "upstream", "downstream", or a list.
static func select_cities(selector: Variant) -> Array[String]:
	var out: Array[String] = []
	if selector is Array:
		for entry: Variant in selector:
			for id: String in select_cities(entry):
				if not out.has(id):
					out.append(id)
		return out
	var key := String(selector)
	for def: Dictionary in cities():
		var id := String(def["id"])
		if key == "all" or key == id or (key != "" and key == String(def.get("river_side", ""))):
			out.append(id)
	return out


## Every place an expedition can go: the authored destinations, then one envoy destination
## per rival city (same id as the city).
static func destinations() -> Array:
	return _ensure()["destination_list"]


static func destination(destination_id: String) -> Dictionary:
	return _ensure()["destinations"].get(destination_id, {})


static func contracts() -> Dictionary:
	return table().get("contracts", {})


static func contract_kinds() -> Array:
	return contracts().get("kinds", [])


static func contract_kind(kind_id: String) -> Dictionary:
	return _ensure()["kinds"].get(kind_id, {})


static func reactions() -> Array:
	return table().get("reactions", [])


static func stances() -> Array:
	return table().get("settings", {}).get("stances", [])


## Stance id for a relation value ("hostile" .. "allied").
static func stance_for(value: float) -> String:
	var list := stances()
	for def: Dictionary in list:
		if value >= float(def.get("min", -100.0)):
			return String(def["id"])
	return String(list[list.size() - 1]["id"]) if not list.is_empty() else "neutral"


static func stance_name(stance_id: String) -> String:
	for def: Dictionary in stances():
		if String(def["id"]) == stance_id:
			return String(def.get("name", stance_id.capitalize()))
	return stance_id.capitalize()


## Straight-line distance between two [x, y] map positions.
static func distance(a: Variant, b: Variant) -> float:
	return Vector2(float(a[0]), float(a[1])).distance_to(Vector2(float(b[0]), float(b[1])))


static func _ensure() -> Dictionary:
	var data := table()
	if not _index.is_empty() and is_same(_source, data):
		return _index
	_source = data
	var city_index := {}
	for def: Dictionary in data.get("cities", []):
		city_index[String(def["id"])] = def
	var kind_index := {}
	for def: Dictionary in data.get("contracts", {}).get("kinds", []):
		kind_index[String(def["id"])] = def
	var list: Array = []
	var dest_index := {}
	for def: Dictionary in data.get("destinations", []):
		list.append(def)
		dest_index[String(def["id"])] = def
	var template: Dictionary = data.get("envoy", {})
	var home_pos: Variant = data.get("home", {}).get("map_pos", [0.5, 0.5])
	for def: Dictionary in data.get("cities", []):
		var envoy := _envoy_destination(template, def, home_pos)
		list.append(envoy)
		dest_index[String(envoy["id"])] = envoy
	_index = {"cities": city_index, "kinds": kind_index, "destinations": dest_index, "destination_list": list}
	return _index


static func _envoy_destination(template: Dictionary, city_def: Dictionary, home_pos: Variant) -> Dictionary:
	var out := template.duplicate(true)
	var values := {"city": String(city_def.get("name", "")), "ensi": String(city_def.get("ensi", ""))}
	var span := distance(home_pos, city_def["map_pos"])
	out["id"] = String(city_def["id"])
	out["city"] = String(city_def["id"])
	out["river_side"] = String(city_def.get("river_side", ""))
	out["name"] = values["city"]
	out["title"] = "Court of %s" % values["ensi"]
	out["map_pos"] = city_def["map_pos"]
	out["path"] = [home_pos, city_def["map_pos"]]
	out["expedition_name"] = String(template.get("expedition_name", "Envoy to {city}")).format(values)
	out["description"] = String(template.get("description", "")).format(values)
	out["days"] = int(roundf(float(template.get("days_base", 8)) + span * float(template.get("days_per_distance", 60))))
	return out
