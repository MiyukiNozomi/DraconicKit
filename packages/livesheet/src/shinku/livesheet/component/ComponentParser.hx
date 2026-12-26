package shinku.livesheet.component;

import haxe.Exception;
import shinku.livesheet.component.Ast;

using StringTools;

class HTMLParser {
	static final VOID_ELEMENTS = [
		"area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"
	];

	static final DIRECTIVE_KINDS:Map<String, DirectiveKind> = [
		"on" => On,
		"bind" => Bind,
		"class" => ClassDirective,
		"style" => StyleDirective,
		"use" => Use,
		"transition" => Transition,
		"in" => In,
		"out" => Out,
		"animate" => Animate,
		"let" => Let,
	];

	static final IDENT_START = ~/[A-Za-z_$]/;
	static final IDENT_PART = ~/[A-Za-z0-9_$]/;
	static final TAG_PART = ~/[A-Za-z0-9:_.\-]/;
	static final EACH_AS = ~/^([\s\S]*?)\s+as\s+([\s\S]+)$/;
	static final EACH_KEY = ~/^([\s\S]*?)\s*\(([\s\S]*)\)$/;
	static final EACH_INDEX = ~/^([\s\S]*),\s*([A-Za-z_$][A-Za-z0-9_$]*)$/;
	static final AWAIT_INLINE = ~/^([\s\S]*?)\s+(then|catch)(\s+([\s\S]*?))?\s*$/;
	static final SNIPPET = ~/^\s*([A-Za-z_$][A-Za-z0-9_$]*)\s*\(([\s\S]*)\)\s*$/;

	final src:String;
	var pos:Int = 0;

	public function new(src:String) {
		this.src = src;
	}

	/** Parses a whole Svelte component into its top-level nodes. */
	public static function parse(src:String):Array<HTMLNode> {
		final p = new HTMLParser(src);
		final nodes = p.parseNodes();
		if (!p.eof())
			throw p.error("Unexpected closing tag or block");
		return nodes;
	}

	// ---- fragments -------------------------------------------------------

	function parseNodes():Array<HTMLNode> {
		final out:Array<HTMLNode> = [];
		while (!eof() && !peekStr("</") && !peekStr("{:") && !peekStr("{/"))
			out.push(parseNode());
		return out;
	}

	function parseNode():HTMLNode {
		final start = pos;
		if (peek() == "<") {
			if (peekStr("<!--"))
				return parseComment();
			if (peekStr("<!"))
				return parseDoctype();
			return parseElement();
		}
		if (peek() == "{") {
			if (peekStr("{#"))
				return parseBlock();
			if (peekStr("{@"))
				return parseTag();
			pos++;
			final code = readExpression();
			return Interpolation(code, span(start));
		}
		return parseText();
	}

	function parseText():HTMLNode {
		final start = pos;
		while (!eof() && peek() != "<" && peek() != "{")
			pos++;
		return Text(src.substring(start, pos), span(start));
	}

	function parseComment():HTMLNode {
		final start = pos;
		final end = src.indexOf("-->", pos + 4);
		if (end < 0)
			throw error("Unterminated comment");
		final value = src.substring(pos + 4, end);
		pos = end + 3;
		return Comment(value, span(start));
	}

	function parseDoctype():HTMLNode {
		final start = pos;
		final end = src.indexOf(">", pos);
		if (end < 0)
			throw error("Unterminated doctype");
		final value = src.substring(pos + 2, end).trim();
		pos = end + 1;
		return Doctype(value, span(start));
	}

	// ---- elements --------------------------------------------------------

	function parseElement():HTMLNode {
		final start = pos;
		pos++; // <
		final tag = readTagName();
		if (tag == "")
			throw error("Expected a tag name");
		final attributes = parseAttributes();

		if (peekStr("/>")) {
			pos += 2;
			return Element(tag, attributes, [], true, span(start));
		}
		expect(">");

		if (tag == "script" || tag == "style") {
			final code = readRawUntilClose(tag);
			return tag == "script" ? Script(attributes, code, span(start)) : Style(attributes, code, span(start));
		}
		if (VOID_ELEMENTS.contains(tag.toLowerCase()))
			return Element(tag, attributes, [], false, span(start));

		final children = parseNodes();
		expectClosingTag(tag);
		return Element(tag, attributes, children, false, span(start));
	}

	function readRawUntilClose(tag:String):String {
		final close = "</" + tag;
		final end = src.indexOf(close, pos);
		if (end < 0)
			throw error("Unclosed <" + tag + ">");
		final code = src.substring(pos, end);
		pos = end + close.length;
		skipWs();
		expect(">");
		return code;
	}

	function expectClosingTag(tag:String):Void {
		if (!peekStr("</"))
			throw error("Unclosed <" + tag + ">");
		pos += 2;
		final name = readTagName();
		if (name != tag)
			throw error("Expected </" + tag + "> but found </" + name + ">");
		skipWs();
		expect(">");
	}

	function parseAttributes():Array<Attribute> {
		final out:Array<Attribute> = [];
		while (true) {
			skipWs();
			if (eof())
				throw error("Unterminated tag");
			if (peek() == ">" || peekStr("/>"))
				break;
			out.push(parseAttribute());
		}
		return out;
	}

	function parseAttribute():Attribute {
		final start = pos;
		if (peek() == "{") {
			pos++;
			skipWs();
			if (peekStr("...")) {
				pos += 3;
				final code = readExpression();
				return Spread(code, span(start));
			}
			final code = readExpression();
			return Plain(code, Expr(code), span(start));
		}

		final name = readAttrName();
		if (name == "")
			throw error("Unexpected character in tag");

		final colon = name.indexOf(":");
		if (colon < 0)
			return Plain(name, parseAttrValue(), span(start));

		final prefix = name.substr(0, colon);
		final kind = DIRECTIVE_KINDS.get(prefix);
		if (kind == null)
			throw error("Unknown directive prefix \"" + prefix + ":\"");
		final parts = name.substr(colon + 1).split("|");
		final dname = parts.shift() ?? "";
		return Directive(kind, dname, parts, parseAttrValue(), span(start));
	}

	function readAttrName():String {
		final start = pos;
		while (!eof()) {
			final c = peek();
			if (isWs(c) || c == "=" || c == ">" || c == "/" || c == "\"" || c == "'" || c == "<")
				break;
			pos++;
		}
		return src.substring(start, pos);
	}

	function parseAttrValue():AttrValue {
		final save = pos;
		skipWs();
		if (peek() != "=") {
			pos = save;
			return NoValue;
		}
		pos++;
		skipWs();

		final q = peek();
		if (q == "\"" || q == "'") {
			pos++;
			final parts:Array<AttrPart> = [];
			var text = "";
			var buf = "";
			var hasCode = false;
			while (!eof() && peek() != q) {
				if (peek() == "{") {
					if (buf != "") {
						parts.push(Chunk(buf));
						buf = "";
					}
					pos++;
					parts.push(Code(readExpression()));
					hasCode = true;
				} else {
					buf += peek();
					text += peek();
					pos++;
				}
			}
			if (eof())
				throw error("Unterminated attribute value");
			pos++;
			if (!hasCode)
				return Literal(text);
			if (buf != "")
				parts.push(Chunk(buf));
			return Concat(parts);
		}

		if (q == "{") {
			pos++;
			return Expr(readExpression());
		}

		final start = pos;
		while (!eof() && !isWs(peek()) && peek() != ">" && !peekStr("/>"))
			pos++;
		return Literal(src.substring(start, pos));
	}

	// ---- svelte blocks and tags ------------------------------------------

	function parseBlock():HTMLNode {
		final start = pos;
		pos += 2; // {#
		final kw = readIdent();
		skipWs();
		switch (kw) {
			case "if":
				return parseIf(start);
			case "each":
				return parseEach(start);
			case "await":
				return parseAwait(start);
			case "key":
				final expr = readExpression();
				final body = parseNodes();
				expectBlockEnd("key");
				return Key(expr, body, span(start));
			case "snippet":
				final header = readExpression();
				if (!SNIPPET.match(header))
					throw error("Invalid snippet declaration");
				final name = SNIPPET.matched(1);
				final params = SNIPPET.matched(2).trim();
				final body = parseNodes();
				expectBlockEnd("snippet");
				return Snippet(name, params, body, span(start));
			default:
				throw error("Unknown block {#" + kw + "}");
		}
	}

	/** Called with pos at the start of the test expression. */
	function parseIf(start:Int):HTMLNode {
		final test = readExpression();
		final consequent = parseNodes();

		if (peekStr("{:")) {
			final branchStart = pos;
			pos += 2;
			skipWs();
			if (peekWord("else")) {
				pos += 4;
				skipWs();
				if (peekWord("if")) {
					pos += 2;
					skipWs();
					// the nested call consumes the single shared {/if}
					final nested = parseIf(branchStart);
					return If(test, consequent, [nested], span(start));
				}
				expect("}");
				final alternate = parseNodes();
				expectBlockEnd("if");
				return If(test, consequent, alternate, span(start));
			}
			throw error("Expected {:else} in if block");
		}

		expectBlockEnd("if");
		return If(test, consequent, null, span(start));
	}

	function parseEach(start:Int):HTMLNode {
		final header = readExpression();
		var expr = header;
		var context:Null<String> = null;
		var index:Null<String> = null;
		var key:Null<String> = null;

		if (EACH_AS.match(header)) {
			expr = EACH_AS.matched(1).trim();
			var rest = EACH_AS.matched(2).trim();
			if (EACH_KEY.match(rest)) {
				key = EACH_KEY.matched(2).trim();
				rest = EACH_KEY.matched(1).trim();
			}
			if (EACH_INDEX.match(rest)) {
				index = EACH_INDEX.matched(2);
				rest = EACH_INDEX.matched(1).trim();
			}
			context = rest;
		}

		final body = parseNodes();
		var fallback:Null<Array<HTMLNode>> = null;
		if (peekStr("{:")) {
			pos += 2;
			skipWs();
			expectWord("else");
			skipWs();
			expect("}");
			fallback = parseNodes();
		}
		expectBlockEnd("each");
		return Each(expr, context, index, key, body, fallback, span(start));
	}

	function parseAwait(start:Int):HTMLNode {
		final header = readExpression();
		var expr = header;
		var inlineKw:Null<String> = null;
		var inlineBinding:Null<String> = null;
		if (AWAIT_INLINE.match(header)) {
			expr = AWAIT_INLINE.matched(1).trim();
			inlineKw = AWAIT_INLINE.matched(2);
			inlineBinding = nullIfEmpty(AWAIT_INLINE.matched(4));
		}

		var pending:Null<Array<HTMLNode>> = null;
		var then:Null<Branch> = null;
		var catchBranch:Null<Branch> = null;

		final first = parseNodes();
		switch (inlineKw) {
			case "then":
				then = {binding: inlineBinding, body: first};
			case "catch":
				catchBranch = {binding: inlineBinding, body: first};
			default:
				pending = first;
		}

		while (peekStr("{:")) {
			pos += 2;
			skipWs();
			final kw = readIdent();
			skipWs();
			final binding = nullIfEmpty(readExpression());
			final body = parseNodes();
			switch (kw) {
				case "then":
					then = {binding: binding, body: body};
				case "catch":
					catchBranch = {binding: binding, body: body};
				default:
					throw error("Unexpected {:" + kw + "} in await block");
			}
		}

		expectBlockEnd("await");
		return Await(expr, pending, then, catchBranch, span(start));
	}

	function parseTag():HTMLNode {
		final start = pos;
		pos += 2; // {@
		final kw = readIdent();
		skipWs();
		switch (kw) {
			case "html":
				return HtmlTag(readExpression(), span(start));
			case "debug":
				return DebugTag(splitList(readExpression()), span(start));
			case "const":
				return ConstTag(readExpression(), span(start));
			case "render":
				return RenderTag(readExpression(), span(start));
			case "attach":
				return AttachTag(readExpression(), span(start));
			default:
				throw error("Unknown tag {@" + kw + "}");
		}
	}

	// ---- low-level helpers -----------------------------------------------

	/**
	 * Reads a JS-ish expression up to its closing `}` (consumed) and returns it trimmed.
	 * Tracks nested brackets and skips string literals, so `{a ? "}" : b}` works.
	 */
	function readExpression():String {
		final start = pos;
		var depth = 0;
		while (!eof()) {
			final c = peek();
			if (c == "\"" || c == "'" || c == "`") {
				skipString(c);
			} else if (c == "{" || c == "(" || c == "[") {
				depth++;
				pos++;
			} else if (c == "}" || c == ")" || c == "]") {
				if (depth == 0) {
					if (c != "}")
						throw error("Unbalanced " + c);
					final code = src.substring(start, pos).trim();
					pos++;
					return code;
				}
				depth--;
				pos++;
			} else {
				pos++;
			}
		}
		throw error("Unterminated {...} expression");
	}

	function skipString(q:String):Void {
		pos++;
		while (!eof() && peek() != q)
			pos += (peek() == "\\" ? 2 : 1);
		if (eof())
			throw error("Unterminated string");
		pos++;
	}

	function expectBlockEnd(name:String):Void {
		if (!peekStr("{/"))
			throw error("Expected {/" + name + "}");
		pos += 2;
		skipWs();
		if (readIdent() != name)
			throw error("Expected {/" + name + "}");
		skipWs();
		expect("}");
	}

	function expectWord(word:String):Void {
		if (readIdent() != word)
			throw error("Expected \"" + word + "\"");
	}

	function expect(s:String):Void {
		if (!peekStr(s))
			throw error("Expected \"" + s + "\"");
		pos += s.length;
	}

	function readIdent():String {
		final start = pos;
		if (!eof() && IDENT_START.match(peek())) {
			pos++;
			while (!eof() && IDENT_PART.match(peek()))
				pos++;
		}
		return src.substring(start, pos);
	}

	function readTagName():String {
		final start = pos;
		while (!eof() && TAG_PART.match(peek()))
			pos++;
		return src.substring(start, pos);
	}

	function peekWord(word:String):Bool {
		return peekStr(word) && !IDENT_PART.match(src.charAt(pos + word.length));
	}

	inline function peek():String
		return eof() ? "" : src.charAt(pos);

	inline function peekStr(s:String):Bool
		return src.substr(pos, s.length) == s;

	inline function eof():Bool
		return pos >= src.length;

	function skipWs():Void {
		while (!eof() && isWs(peek()))
			pos++;
	}

	static inline function isWs(c:String):Bool
		return c == " " || c == "\t" || c == "\n" || c == "\r";

	static function nullIfEmpty(s:Null<String>):Null<String> {
		if (s == null)
			return null;
		final t = s.trim();
		return t == "" ? null : t;
	}

	static function splitList(s:String):Array<String> {
		final t = s.trim();
		return t == "" ? [] : [for (part in t.split(",")) part.trim()];
	}

	inline function span(start:Int):Span
		return {start: start, end: pos};

	inline function error(msg:String)
		new Exception(msg, pos);
}
