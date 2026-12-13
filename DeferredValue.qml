import QtQuick

/**
 * Follows a value that can change many times in a row (for example, the
 * geometry of every window when Hyprland reports them one by one) and
 * publishes it at most once per turn of the event loop, and only if it really
 * changed. Whatever depends on `value` is recomputed once per batch of
 * changes instead of once per change.
 *
 * A change for which `immediate` returns true (for example, a window that
 * leaves the list) is published at once, so the view reacts without waiting.
 */
QtObject {
  id: deferred

  /** Value to follow; usually a binding. */
  property var source
  /**
   * Latest value published. It starts with the source of creation; a binding
   * here would follow every change and the deferral would not apply.
   */
  property var value
  Component.onCompleted: value = source
  /**
   * Tells whether two values are the same, so an identical one is not
   * published again. By default, by their JSON.
   */
  property var equal: (previous, next) => JSON.stringify(previous) === JSON.stringify(next)
  /** Tells whether a change must be published at once instead of waiting. */
  property var immediate: (previous, next) => false

  onSourceChanged: {
    if (immediate(value, source)) publish()
    // Qt.callLater runs one call for several requests in the same turn.
    else Qt.callLater(publish)
  }

  /** Publishes the current source now, if it differs from the published one. */
  function publish() {
    if (!equal(value, source)) value = source
  }
}
