/// How reasoning and tool activity is presented in a chat turn.
enum ActivityDisplay {
  /// Show the current step while streaming, then collapse the whole group to a
  /// single summary row once the turn finishes.
  autoCollapse,

  /// Always expand both the group and every step's details.
  alwaysExpand,

  /// Do not render reasoning or tool activity at all.
  hidden,
}
