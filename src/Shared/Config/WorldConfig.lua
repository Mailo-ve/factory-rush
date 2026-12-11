-- WorldConfig.lua
-- Owns: movement speeds and the shape of the walkable world outside the field
-- SprintController reads the speeds and road zones; tools/generators/BuildBounds.lua reads
-- the same road zones to lay the asphalt, so the speed boost always matches the road.
-- Layout plan: docs/MAP_LAYOUT.md and docs/map-layout.svg

return {
    WALK_SPEED   = 16,
    SPRINT_SPEED = 26,

    -- On the ring road around the field, walking and sprinting are this much faster
    ROAD_SPEED_MULTIPLIER = 1.5,
    ROAD_CHECK_INTERVAL   = 0.2,   -- seconds between "am I on the road" checks
    ROAD_MAX_HEIGHT       = 12,    -- above this (on a roof, mid-jump off a ledge) no boost

    -- Outer edge of the walkable world (studs). BuildBounds puts the edge buildings
    -- and invisible walls here; BuildBounds and BuildLobby_v2 keep distant skyline
    -- towers outside it. East of x = EAST_X the lobby and its street close the world.
    BOUNDARY = {
        WEST_X  = -400,
        NORTH_Z = -320,   -- the south edge is at +320
        EAST_X  = 340,
    },

    -- Road rectangles in world X/Z: min and max corners (Vector2 = (x, z)).
    -- They start just outside the fence arms (x 212, z 132), so match players never get the boost.
    ROADS = {
        { name = "North", min = Vector2.new(-238, -158), max = Vector2.new(238, -134) },
        { name = "South", min = Vector2.new(-238, 134),  max = Vector2.new(238, 158) },
        { name = "West",  min = Vector2.new(-238, -134), max = Vector2.new(-214, 134) },
        -- east side: the corridor between the fence and the lobby, including the west street
        { name = "East",  min = Vector2.new(214, -158),  max = Vector2.new(276, 158) },
    },
}
