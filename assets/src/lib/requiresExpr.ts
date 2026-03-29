/**
 * Boolean expression evaluator for task `requires` fields.
 *
 * Grammar:
 *   expr   := or
 *   or     := and ('OR' and)*
 *   and    := not ('AND' not)*
 *   not    := 'NOT' atom | atom
 *   atom   := '(' expr ')' | tag
 *
 * Tags are matched against the `offers` array (case-sensitive).
 * Keywords AND/OR/NOT are matched case-insensitively.
 * `offers` containing '*' satisfies any expression.
 *
 * Throws on syntax errors (unknown tokens, unclosed parens, etc.).
 */
export function evaluateRequires(
  expr: string | null | undefined,
  offers: string[],
): boolean {
  if (!expr?.trim()) return true;
  if (offers.includes("*")) return true;

  const tokens = expr.match(/[a-z0-9-]+|\(|\)/gi) ?? [];
  let pos = 0;
  const peek = () => tokens[pos];
  const consume = () => tokens[pos++];

  const parseOr = (): boolean => {
    let v = parseAnd();
    while (peek()?.toUpperCase() === "OR") {
      consume();
      v = parseAnd() || v;
    }
    return v;
  };
  const parseAnd = (): boolean => {
    let v = parseNot();
    while (peek()?.toUpperCase() === "AND") {
      consume();
      v = parseNot() && v;
    }
    return v;
  };
  const parseNot = (): boolean => {
    if (peek()?.toUpperCase() === "NOT") {
      consume();
      return !parseAtom();
    }
    return parseAtom();
  };
  const parseAtom = (): boolean => {
    if (peek() === "(") {
      consume();
      const v = parseOr();
      consume();
      return v;
    }
    const tok = consume();
    if (tok === undefined) throw new Error("Unexpected end of expression");
    return offers.includes(tok);
  };

  const result = parseOr();
  if (pos < tokens.length)
    throw new Error(`Unexpected token: "${tokens[pos]}"`);
  return result;
}

/** Evaluates the expression, returning `true` on any parse error (permissive). */
export function tryEvaluateRequires(
  expr: string | null | undefined,
  offers: string[],
): boolean {
  try {
    return evaluateRequires(expr, offers);
  } catch {
    return true;
  }
}
