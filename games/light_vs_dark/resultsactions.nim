type MatchExitAction* = enum
  NoMatchExit, ReturnToLobby, Rematch, WatchReplay, ReturnToMenu, ReplayAgain

var matchExitAction*: MatchExitAction
