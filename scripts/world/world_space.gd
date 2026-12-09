extends RefCounted
## Tile <-> world-space conventions shared by every 3D view.
## Tile (x, y) covers world X in [x, x+1] and Z in [y, y+1]; +Y is up.
## Ground surface of elevation e is at Y = e * ELEV_STEP. Building models use 8 voxels per tile.

const TILE_SIZE := 1.0
const ELEV_STEP := 0.5
const VOXEL_SIZE := 0.125
## How far below a tile's ground surface canal water sits.
const CANAL_WATER_DEPTH := 0.12


static func surface_y(elevation: float) -> float:
	return elevation * ELEV_STEP


## Y of the river / flood water surface for a BasinGrid.flood_level.
static func water_y(flood_level: float) -> float:
	return flood_level * ELEV_STEP


static func tile_center(x: int, y: int, elevation: float = 0.0) -> Vector3:
	return Vector3(x + 0.5, elevation * ELEV_STEP, y + 0.5)


## World position of the centre of a footprint rect at ground level.
static func rect_center(rect: Rect2i, elevation: float = 0.0) -> Vector3:
	return Vector3(rect.position.x + rect.size.x * 0.5, elevation * ELEV_STEP, rect.position.y + rect.size.y * 0.5)


static func world_to_tile(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x), floori(pos.z))
