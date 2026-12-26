.pragma library

// What releasing the modifier of a held gesture does in the window switcher
// (Overview.qml). It is pure logic, kept apart from the QML so it can be
// tested with node (tests/).

/**
 * Determina si soltar Super alterna la visibilidad de la grilla.
 * Al recorrer varias ventanas con Super sostenido o usar Alt + `,
 * soltar el modificador confirma la selección.
 *
 * @param {string} mode - Modo de presentación, "grid" o "single".
 * @param {number} presses - Pulsaciones y repeticiones de Tab en este gesto.
 * @returns {boolean} Indica si el gesto abre o cierra la grilla sin elegir.
 */
function togglesGridOnRelease(mode, presses) {
  return mode === "grid" && presses <= 1
}
