extends RefCounted

# Latitude increases from -Y to +Y, longitude from +Z towards +X.
# Share one vertex per pole so even tiny eyes have no seams or zero-area faces.
static func close_latitudes(buf, grid: Array[PackedInt32Array]) -> void:
	var last := grid.size() - 1
	var sides := grid[1].size()
	for i in sides:
		var j := (i + 1) % sides
		buf.add_tri(grid[0][0], grid[1][i], grid[1][j])
		for k in range(1, last - 1):
			buf.add_quad(grid[k][i], grid[k+1][i], grid[k+1][j], grid[k][j])
		buf.add_tri(grid[last][0], grid[last-1][j], grid[last-1][i])
