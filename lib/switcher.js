.pragma library

// What releasing the modifier of a held gesture does in the window switcher
// (Overview.qml). It is pure logic, kept apart from the QML so it can be
// tested with node (tests/).

/**
 * Whether releasing the modifier leaves the view open instead of picking the
 * marked window. Super + Tab pressed once and released opens the grid like
 * three fingers up (it stays open to pick with the mouse or the keyboard);
 * holding Super and pressing Tab again walks the windows, and releasing it
 * picks the marked one. Alt + ` (single) always picks.
 *
 * @param {string} mode "grid" or "single".
 * @param {number} presses Tab presses (including repeats while held) of the
 *   gesture that ends.
 * @returns {boolean} True to stay open.
 */
function staysOpenOnRelease(mode, presses) {
  return mode === "grid" && presses <= 1
}
