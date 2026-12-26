/** Mantiene los decimales como fracciones hasta el último paso. Deja de
 * calcular si una operación intermedia no es representable o divide por cero. */
function fraction(numerator, denominator = 1) {
  if (!denominator || !Number.isSafeInteger(numerator) || !Number.isSafeInteger(denominator)) return null
  let divisor = Math.abs(numerator)
  let remainder = Math.abs(denominator)
  while (remainder) {
    const next = divisor % remainder
    divisor = remainder
    remainder = next
  }
  return { numerator: numerator / divisor, denominator: denominator / divisor }
}

function combine(left, operator, right) {
  if (!left || !right) return null
  if (operator === "*") return fraction(left.numerator * right.numerator, left.denominator * right.denominator)
  if (operator === "/") return fraction(left.numerator * right.denominator, left.denominator * right.numerator)
  const first = left.numerator * right.denominator
  const second = right.numerator * left.denominator
  if (!Number.isSafeInteger(first) || !Number.isSafeInteger(second)) return null
  return fraction(operator === "+" ? first + second : first - second, left.denominator * right.denominator)
}

/**
 * Aritmética local de la barra, con coma o punto decimal. Solo acepta números,
 * signos y paréntesis. Una expresión parcial o fuera de rango no da resultado.
 * @param {string} input Texto ingresado en la búsqueda.
 * @returns {number|null} Resultado finito o null si aún no hay una operación.
 */
export function calculate(input) {
  if (input.length > 100 || !/[+*/×÷-]/.test(input)) return null
  // Fechas y códigos con ceros iniciales suelen nombrar documentos.
  const calendarDate = /^(?:19|20)\d{2}-(?:0[1-9]|1[0-2])(?:-(?:0[1-9]|[12]\d|3[01]))?$/
  if (calendarDate.test(input) || /^0\d+(?:-\d+)+$/.test(input)) return null
  const tokens = input.replace(/,/g, ".").replace(/×/g, "*").replace(/÷/g, "/")
    .match(/\d+(?:\.\d+)?|\.\d+|\S/g) || []
  let position = 0
  let operations = 0

  function factor() {
    const token = tokens[position++]
    if (token === "-") return combine(fraction(0), "-", factor())
    if (token === "(") {
      const value = expression()
      return tokens[position++] === ")" ? value : null
    }
    if (!/^(?:\d+|\d*\.\d+)$/.test(token)) return null
    const [whole, decimals = ""] = token.split(".")
    return fraction(Number(whole + decimals), 10 ** decimals.length)
  }

  function product() {
    let value = factor()
    while (tokens[position] === "*" || tokens[position] === "/") {
      operations++
      value = combine(value, tokens[position++], factor())
    }
    return value
  }

  function expression() {
    let value = product()
    while (tokens[position] === "+" || tokens[position] === "-") {
      operations++
      value = combine(value, tokens[position++], product())
    }
    return value
  }

  const result = expression()
  if (!operations || position !== tokens.length || !result) return null
  return result.numerator / result.denominator
}
