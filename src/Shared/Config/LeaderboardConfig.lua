-- LeaderboardConfig.lua
-- Owns: the lobby leaderboard boards' settings
-- LeaderboardService reads this. Nothing here is code.

return {
    -- rows shown on each board
    TOP_COUNT = 10,

    -- seconds between board refreshes. Each refresh reads both stores once,
    -- far inside the DataStore read budget.
    REFRESH_SECONDS = 120,

    -- one entry per board. `store` is the OrderedDataStore name; changing it
    -- starts that board empty. `part` is the board's name under
    -- workspace.LobbyScenery.Boards (built by tools/generators/BuildLobby_v2.lua).
    BOARDS = {
        { id = "wins",   store = "Leaderboard_Wins_v1",   part = "LeaderboardWins",
          title = "TOP WINS",    format = "count" },
        { id = "earned", store = "Leaderboard_Earned_v1", part = "LeaderboardMoney",
          title = "TOP EARNERS", format = "money" },
    },
}
