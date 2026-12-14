package shinku.livesheet.component.css;

import common.ParseError;
import common.Span;
import shinku.livesheet.component.css.Ast;

class CSSParser {
	static final DIGIT = ~/[0-9]/;
	static final ALPHA = ~/[A-Za-z]/;
	static final NAME_PART = ~/[A-Za-z0-9_\-]/;
	static final IMPORTANT = ~/!\s*important\s*$/i;

	final src:String;
	var pos:Int = 0;

	public function new(src:String) {
		this.src = src;
	}

	/** Parses a stylesheet (or a Svelte `<style>` body) into top-level nodes. */
	public static function parseStylesheet(src:String):Array<Node> {
		return new CSSParser(src).parseList(false);
	}

	/** Parses a selector list such as `a > b, .c`. */
	public static function parseSelector(src:String):Array<ComplexSelector> {
		return new CSSParser(src).selectorList();
	}

	/** Parses a declaration value such as `1px solid red`. */
	public static function parseValue(src:String):Array<CssValue> {
		return new CSSParser(src).values(false);
	}

	// ---- statements ------------------------------------------------------

	function parseList(nested:Bool):Array<Node> {
		final out:Array<Node> = [];
		while (true) {
			skipWs();
			if (eof()) {
				if (nested)
					throw error("Unclosed block");
				break;
			}
			final c = peek();
			if (c == "}") {
				if (!nested)
					throw error("Unexpected }");
				break;
			}
			if (c == ";") {
				pos++;
				continue;
			}
			if (peekStr("/*")) {
				out.push(parseComment());
				continue;
			}
			out.push(parseStatement());
		}
		return out;
	}

	function parseStatement():Node {
		if (peek() == "@")
			return parseAtRule();
		final stop = findTop(";{}");
		final c = stop < src.length ? src.charAt(stop) : "";
		return c == "{" ? parseRule() : parseDeclaration();
	}

	function parseComment():Node {
		final start = pos;
		final end = src.indexOf("*/", pos + 2);
		if (end < 0)
			throw error("Unterminated comment");
		final text = src.substring(pos + 2, end);
		pos = end + 2;
		return Comment(text, span(start));
	}

	function parseRule():Node {
		final start = pos;
		final brace = findTop("{");
		final selectors = new CSSParser(src.substring(pos, brace)).selectorList();
		pos = brace + 1;
		final children = parseList(true);
		expect("}");
		return Rule(selectors, children, span(start));
	}

	function parseAtRule():Node {
		final start = pos;
		pos++; // @
		final name = readName();
		final stop = findTop(";{}");
		final prelude = src.substring(pos, stop).trim();
		pos = stop;
		if (peek() == "{") {
			pos++;
			final block = parseList(true);
			expect("}");
			return AtRule(name, prelude, block, span(start));
		}
		if (peek() == ";")
			pos++;
		return AtRule(name, prelude, null, span(start));
	}

	function parseDeclaration():Node {
		final start = pos;
		final stop = findTop(";}");
		final text = src.substring(pos, stop);
		pos = stop;
		if (peek() == ";")
			pos++;

		final colon = text.indexOf(":");
		if (colon < 0)
			throw error("Expected ':' in declaration");
		final property = text.substr(0, colon).trim();
		var rawValue = text.substr(colon + 1);
		final important = IMPORTANT.match(rawValue);
		if (important)
			rawValue = IMPORTANT.replace(rawValue, "");
		return Declaration(property, new CSSParser(rawValue).values(false), important, span(start));
	}

	/**
	 * Index of the first character in `stops` that is outside strings, comments
	 * and brackets, or src.length if none. Does not move pos.
	 */
	function findTop(stops:String):Int {
		var i = pos;
		var depth = 0;
		while (i < src.length) {
			final c = src.charAt(i);
			if (c == "\"" || c == "'") {
				i = skipStringFrom(i);
				continue;
			}
			if (c == "/" && src.charAt(i + 1) == "*") {
				final end = src.indexOf("*/", i + 2);
				i = end < 0 ? src.length : end + 2;
				continue;
			}
			if (c == "(" || c == "[") {
				depth++;
			} else if (c == ")" || c == "]") {
				if (depth > 0)
					depth--;
			} else if (depth == 0 && stops.indexOf(c) >= 0) {
				return i;
			}
			i++;
		}
		return src.length;
	}

	function skipStringFrom(i:Int):Int {
		final q = src.charAt(i);
		var j = i + 1;
		while (j < src.length && src.charAt(j) != q)
			j += (src.charAt(j) == "\\" ? 2 : 1);
		return j + 1;
	}

	// ---- selectors -------------------------------------------------------

	public function selectorList():Array<ComplexSelector> {
		final out:Array<ComplexSelector> = [];
		skipWs();
		while (!eof()) {
			out.push(complex());
			skipWs();
			if (peek() == ",") {
				pos++;
				skipWs();
			} else if (!eof()) {
				throw error("Unexpected character in selector");
			}
		}
		return out;
	}

	function complex():ComplexSelector {
		final out:ComplexSelector = [];
		var comb = None;
		while (true) {
			skipWs();
			if (eof() || peek() == ",")
				break;
			final c = peek();
			if (c == ">") {
				comb = Child;
				pos++;
				continue;
			}
			if (c == "+") {
				comb = NextSibling;
				pos++;
				continue;
			}
			if (c == "~") {
				comb = SubsequentSibling;
				pos++;
				continue;
			}
			if (out.length > 0 && comb == None)
				comb = Descendant;
			final simples = compound();
			if (simples.length == 0)
				throw error("Invalid selector");
			out.push({combinator: comb, simples: simples});
			comb = None;
		}
		if (out.length == 0)
			throw error("Empty selector");
		return out;
	}

	function compound():Array<SimpleSelector> {
		final out:Array<SimpleSelector> = [];
		while (!eof()) {
			final c = peek();
			if (c == "*") {
				pos++;
				out.push(Universal);
			} else if (c == "&") {
				pos++;
				out.push(Nesting);
			} else if (c == "#") {
				pos++;
				out.push(IdSel(readName()));
			} else if (c == ".") {
				pos++;
				out.push(ClassSel(readName()));
			} else if (c == "[") {
				pos++;
				out.push(attribute());
			} else if (c == ":") {
				pos++;
				out.push(pseudo());
			} else if (DIGIT.match(c)) {
				out.push(percentage());
			} else if (isNameStart(c)) {
				out.push(Tag(readName()));
			} else {
				break;
			}
		}
		return out;
	}

	function attribute():SimpleSelector {
		skipWs();
		final name = readName();
		skipWs();
		if (peek() == "]") {
			pos++;
			return AttrSel(name, null, null);
		}
		var op = peek();
		if (op == "=") {
			pos++;
		} else if ("~|^$*".indexOf(op) >= 0 && src.charAt(pos + 1) == "=") {
			op += "=";
			pos += 2;
		} else {
			throw error("Invalid attribute selector");
		}
		skipWs();
		final value = (peek() == "\"" || peek() == "'") ? readString() : readName();
		while (!eof() && peek() != "]") // ignore flags such as `i`
			pos++;
		if (eof())
			throw error("Unclosed [");
		pos++;
		return AttrSel(name, op, value);
	}

	function pseudo():SimpleSelector {
		if (peek() == ":") {
			pos++;
			return PseudoElement(readName());
		}
		final name = readName();
		var arg:Null<String> = null;
		if (peek() == "(")
			arg = parenContents();
		return PseudoClass(name, arg);
	}

	function percentage():SimpleSelector {
		final start = pos;
		while (!eof() && (DIGIT.match(peek()) || peek() == "."))
			pos++;
		final value = Std.parseFloat(src.substring(start, pos));
		if (peek() == "%")
			pos++;
		return Percentage(value);
	}

	function parenContents():String {
		pos++; // (
		final start = pos;
		var depth = 0;
		while (!eof()) {
			final c = peek();
			if (c == "(") {
				depth++;
			} else if (c == ")") {
				if (depth == 0)
					break;
				depth--;
			}
			pos++;
		}
		if (eof())
			throw error("Unclosed (");
		final text = src.substring(start, pos).trim();
		pos++;
		return text;
	}

	// ---- values ----------------------------------------------------------

	function values(inFunction:Bool):Array<CssValue> {
		final out:Array<CssValue> = [];
		while (true) {
			skipTrivia();
			if (eof())
				break;
			final c = peek();
			if (c == ")") {
				if (inFunction)
					break;
				pos++;
				out.push(Raw(")"));
				continue;
			}
			if (c == "," || c == "/") {
				pos++;
				out.push(Operator(c));
			} else if (c == "\"" || c == "'") {
				out.push(Str(readString()));
			} else if (c == "#") {
				pos++;
				out.push(Hash(readName()));
			} else if (startsNumber()) {
				out.push(readNumber());
			} else if (c == "+" || c == "*" || (c == "-" && !isNameChar(src.charAt(pos + 1)))) {
				pos++;
				out.push(Operator(c));
			} else if (isNameStart(c)) {
				final name = readName();
				if (peek() == "(") {
					pos++;
					out.push(functionCall(name));
				} else {
					out.push(Ident(name));
				}
			} else {
				pos++;
				out.push(Raw(c));
			}
		}
		return out;
	}

	function functionCall(name:String):CssValue {
		skipTrivia();
		// unquoted url(...) is taken literally, since its body is not a value
		if (name.toLowerCase() == "url" && peek() != "\"" && peek() != "'") {
			final start = pos;
			while (!eof() && peek() != ")")
				pos++;
			final raw = src.substring(start, pos).trim();
			closeParen();
			return Func(name, [Str(raw)]);
		}
		final args = values(true);
		closeParen();
		return Func(name, args);
	}

	function closeParen():Void {
		if (peek() != ")")
			throw error("Expected )");
		pos++;
	}

	function startsNumber():Bool {
		final c = peek();
		final next = src.charAt(pos + 1);
		if (DIGIT.match(c))
			return true;
		if (c == ".")
			return DIGIT.match(next);
		if (c == "+" || c == "-")
			return DIGIT.match(next) || (next == "." && DIGIT.match(src.charAt(pos + 2)));
		return false;
	}

	function readNumber():CssValue {
		final start = pos;
		if (peek() == "+" || peek() == "-")
			pos++;
		while (!eof() && DIGIT.match(peek()))
			pos++;
		if (peek() == ".") {
			pos++;
			while (!eof() && DIGIT.match(peek()))
				pos++;
		}
		final value = Std.parseFloat(src.substring(start, pos));
		var unit = "";
		if (peek() == "%") {
			pos++;
			unit = "%";
		} else {
			unit = readName();
		}
		return Number(value, unit);
	}

	function readString():String {
		final q = peek();
		pos++;
		var buf = "";
		while (!eof() && peek() != q) {
			if (peek() == "\\" && pos + 1 < src.length) {
				buf += src.charAt(pos + 1);
				pos += 2;
			} else {
				buf += peek();
				pos++;
			}
		}
		if (eof())
			throw error("Unterminated string");
		pos++;
		return buf;
	}

	// ---- low-level helpers -----------------------------------------------

	function readName():String {
		final start = pos;
		while (!eof() && isNameChar(peek()))
			pos++;
		return src.substring(start, pos);
	}

	static function isNameChar(c:String):Bool
		return c != "" && (NAME_PART.match(c) || c.charCodeAt(0) >= 128);

	static function isNameStart(c:String):Bool
		return c != "" && (c == "-" || c == "_" || ALPHA.match(c) || c.charCodeAt(0) >= 128);

	function expect(s:String):Void {
		if (!peekStr(s))
			throw error("Expected \"" + s + "\"");
		pos += s.length;
	}

	function skipWs():Void {
		while (!eof() && isWs(peek()))
			pos++;
	}

	function skipTrivia():Void {
		while (true) {
			skipWs();
			if (!peekStr("/*"))
				break;
			final end = src.indexOf("*/", pos + 2);
			pos = end < 0 ? src.length : end + 2;
		}
	}

	static inline function isWs(c:String):Bool
		return c == " " || c == "\t" || c == "\n" || c == "\r" || c == "\f";

	inline function peek():String
		return eof() ? "" : src.charAt(pos);

	inline function peekStr(s:String):Bool
		return src.substr(pos, s.length) == s;

	inline function eof():Bool
		return pos >= src.length;

	inline function span(start:Int):Span
		return {start: start, end: pos};

	inline function error(msg:String):ParseError
		return new ParseError(msg, pos);
}