.pragma library

// Slot of the workspace-swipe.qml strip that a repeated shortcut goes to while
// the strip is sliding. It is pure logic, kept apart from the QML so it can be
// tested with node (tests/).

/**
 * Picks the strip slot for a new destination that arrives while the strip is
 * moving, keeping the desktops in order, as on a Mac.
 *
 * - If the destination is already in the strip (including the snapshot, at
 *   slot 0), the strip goes back to that slot.
 * - Otherwise, the strip keeps going toward the destination's side and skips
 *   over the desktops that are on the way: going from 2 to 1, a 3 is placed to
 *   the right of 2 and not on top of the snapshot.
 * - A slot holding a desktop that is not on the way is replaced, except the
 *   snapshot (slot 0), which cannot be changed and is skipped.
 *
 * @param {(position: number) => number} workspaceAt Desktop at each slot
 *   (0 if empty); slot 0 is the snapshot.
 * @param {number[]} positions Occupied slots of the strip, including 0.
 * @param {number} targetIndex Slot the strip is heading to now.
 * @param {number} committedId Desktop at that slot.
 * @param {number} destinationId New desktop.
 * @returns {{ index: number, place: boolean }} The destination slot and whether
 *   the desktop must be placed there (false if it was already there).
 */
function extendTarget(workspaceAt, positions, targetIndex, committedId, destinationId) {
  let existing = null
  for (const position of positions) {
    if (workspaceAt(position) !== destinationId) continue
    if (existing === null || Math.abs(position - targetIndex) < Math.abs(existing - targetIndex)) existing = position
  }
  if (existing !== null) return { index: existing, place: false }

  const direction = destinationId > committedId ? 1 : -1
  const onTheWay = workspaceId => (workspaceId - committedId) * direction > 0 && (destinationId - workspaceId) * direction > 0
  let index = targetIndex + direction
  for (;;) {
    const occupant = workspaceAt(index)
    if (!occupant) return { index: index, place: true }
    if (index !== 0 && !onTheWay(occupant)) return { index: index, place: true }
    index += direction
  }
}
