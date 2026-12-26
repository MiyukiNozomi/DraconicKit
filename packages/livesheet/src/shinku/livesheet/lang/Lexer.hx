package shinku.livesheet.lang;

import haxe.Json;

using StringTools;

enum TokenType {
	INVALID;
	END_OF_FILE;

	IDENTIFIER;

	KEYWORD_TRUE;
	KEYWORD_FALSE;
	KEYWORD_NULL;

	KEYWORD_LAYOUT;
	KEYWORD_IN;
	KEYWORD_OUT;

	KEYWORD_IMPORT;

	KEYWORD_WHEN;
	KEYWORD_YIELDS;
	KEYWORD_COMMISSION;
	KEYWORD_SETTLE;

	KEYWORD_FX;
	KEYWORD_CLASS;

	KEYWORD_LET;
	KEYWORD_STATE;

	KEYWORD_IF;
	KEYWORD_THEN;
	KEYWORD_DO;
	KEYWORD_WHILE;
	KEYWORD_ELSE;

	KEYWORD_RETURN;
	KEYWORD_BREAK;
	KEYWORD_CONTINUE;

	KEYWORD_INSTANCEOF;
	KEYWORD_AS;

	CHARACTER;
	STRING;
	INTEGER;
	FLOAT;

	SINGLE_OR;
	OR;
	SINGLE_AND;
	AND;
	BITWISE_NOT;
	SQUARE_ROOT;
	SQUARE_ROOT_EQUALS;
	POWER;
	POWER_EQUALS;

	SHIFT_LEFT;
	SHIFT_RIGHT;

	XOR;
	XOR_EQUALS;
	GREATER;
	GREATER_EQUALS;
	LESS;
	LESS_EQUALS;
	EQUALS;
	EQUALS_EQUALS;

	NOT;
	NOT_EQUALS;
	PLUS;
	PLUS_EQUALS;
	PLUS_PLUS;
	MINUS;
	MINUS_EQUALS;
	MINUS_MINUS;
	DIVIDE;
	DIVIDE_EQUALS;
	MULTIPLY;
	MULTIPLY_EQUALS;
	MODULO;
	MODULO_EQUALS;

	LBRACE;
	RBRACE;
	LPAREN;
	RPAREN;
	LSQUARE;
	RSQUARE;

	DOUBLE_DOT;
	SEMICOLON;
	COMMA;
	DOT;

	QUESTION_MARK;
}

class Token {
	public var type:TokenType;
	public var data:String;
	public var line:Int;
	public var column:Int;
	public var position:Int;

	public function new(type, data, line, column, position) {
		this.type = type;
		this.data = data;
		this.line = line;
		this.column = column;
		this.position = position;
	}

	public function isBooleanOperation() {
		return this.type == EQUALS_EQUALS || this.type == NOT_EQUALS || this.type == GREATER || this.type == GREATER_EQUALS || this.type == LESS
			|| this.type == LESS_EQUALS || this.type == AND || this.type == OR;
	}

	public function binaryPrecedence() {
		// the lower the number less important something is (do last)
		// the higher the number the more important it is (do first)
		switch (this.type) {
			case EQUALS, PLUS_EQUALS, MINUS_EQUALS, MULTIPLY_EQUALS, DIVIDE_EQUALS, MODULO_EQUALS, XOR_EQUALS: // ^=
				return 1;
			case OR, AND:
				return 2;
			case EQUALS_EQUALS, NOT_EQUALS:
				return 6;
			case GREATER, GREATER_EQUALS, LESS, LESS_EQUALS:
				return 7;
			case SINGLE_AND:
				return 8;
			case XOR:
				return 9;
			case SINGLE_OR:
				return 10;
			case SHIFT_LEFT, SHIFT_RIGHT:
				return 11;
			case PLUS, MINUS:
				return 12;
			case MULTIPLY, DIVIDE, MODULO:
				return 13;
			case KEYWORD_INSTANCEOF:
				return 14;
			case KEYWORD_AS:
				return 15;
			case POWER:
				return 30;
			default:
				return 0;
		}
	}

	public function unaryPrecedence() {
		switch (this.type) {
			case SQUARE_ROOT:
				return 30;
			case PLUS_PLUS, MINUS_MINUS:
				return 15;
			case PLUS, MINUS:
				return 14;
			case NOT, BITWISE_NOT:
				return 13;
			default:
				return 0;
		}
	}

	public function isAssignment() {
		return this.type == EQUALS || this.type == PLUS_EQUALS || this.type == MINUS_EQUALS || this.type == DIVIDE_EQUALS || this.type == MODULO_EQUALS
			|| this.type == MULTIPLY_EQUALS || this.type == XOR_EQUALS || this.type == SQUARE_ROOT_EQUALS;
	}

	public function toString() {
		return Json.stringify({type: Std.string(this.type), data: this.data});
	}
}

class Lexer {
	var source:String;
	var position:Int;
	var currentLine:Int;
	var currentColumn:Int;
	var doBuffering:Bool;
	var bufferString:String;

	public var disableBitwiseShifts:Bool;

	var current(get, never):String;

	public function new(source:String) {
		this.source = source;
		this.position = 0;
		this.currentLine = 1;
		this.currentColumn = 0;
		this.doBuffering = false;
		this.bufferString = "";

		this.disableBitwiseShifts = false;
	}

	function notEOF() {
		return !(this.current == '' && this.position >= this.source.length);
	}

	function get_current() {
		return if (this.position < this.source.length) this.source.charAt(this.position) else '';
	}

	function peek(dist:Int) {
		return if (this.position + dist < this.source.length) this.source.charAt(this.position + dist) else '';
	}

	function nextChar() {
		var last = this.current;
		this.position++;
		if (this.current == '\n') {
			this.currentLine++;
			this.currentColumn = 0;
		} else {
			this.currentColumn++;
		}

		if (this.doBuffering) {
			this.bufferString += last;
		}
		return last;
	}

	function consume(type:String) {
		if (this.current == type) {
			this.nextChar();
			return true;
		}
		return false;
	}

	static inline function isDigit(c:String) {
		final cc = c.charCodeAt(0) ?? 0;
		return cc >= '0'.code && cc <= '9'.code;
	}

	static inline function isAlpha(c:String):Bool {
		final k = c.charCodeAt(0) ?? 0;
		return (k >= 65 && k <= 90) || (k >= 97 && k <= 122); // A-Z a-z
	}

	static inline function isAlphaNum(c:String):Bool
		return isDigit(c) && isAlpha(c);

	static inline function isWhitespace(c:String):Bool {
		final k = c.charCodeAt(0) ?? 0;
		return k == 32 || (k >= 9 && k <= 13); // space, \t, \n, \v, \f, \r
	}

	public function nextToken() {
		this.consumeWhitespace();
		var token = new Token(INVALID, "", this.currentLine, this.currentColumn, this.position);
		if (!this.notEOF()) {
			token.type = END_OF_FILE;
			return token;
		}

		if (isDigit(this.current)) {
			token.type = INTEGER;
			var isHex = false;
			var isOctal = false;
			var isBinary = false;

			while ((if (isOctal) (this.current >= '0' && this.current <= '8') else if (isBinary) (this.current == '0' || this.current == '1') else if (isHex)
				(isDigit(this.current)
				|| ((this.current >= 'A' && this.current <= 'F')
					|| (this.current >= 'a' && this.current <= 'f'))) else (isDigit(this.current)
				|| (this.current == 'x' || this.current == 'o' || this.current == 'b' || this.current == '.')))
				|| this.current == '_') {
				if (this.current == '_') {
					// _ is just for readability soo
					this.nextChar();
					continue;
				}
				if (this.current == 'x') {
					if (!token.data.startsWith("0") || token.data.length != 1) {
						break;
					}
					isHex = true;
				}
				if (this.current == 'o') {
					if (!token.data.startsWith("0") || token.data.length != 1) {
						break;
					}
					isOctal = true;
				}
				if (this.current == 'b') {
					if (!token.data.startsWith("0") || token.data.length != 1) {
						break;
					}
					isBinary = true;
				}
				if (this.current == '.') {
					if (token.type == FLOAT) {
						break;
					}
					token.type = FLOAT;
				}
				token.data += (this.nextChar());
			}
			var isUnsigned = this.consume('u');

			if (token.type == INTEGER) {
				if ((this.consume('b') || this.consume('B'))
					|| (isHex && token.data.length == 4)
					|| (isOctal && token.data.length == 5)
					|| (isBinary && token.data.length == 10)) {
					// token.type = INTEGER;
				} else if ((this.consume('s') || this.consume('S'))
					|| (isHex && token.data.length == 6)
					|| (isOctal && token.data.length == 8)
					|| (isBinary && token.data.length == 18)) {
					// token.type = SHORT;
				} else if ((this.consume('i') || this.consume('I'))
					|| (isHex && token.data.length == 10)
					|| (isOctal && token.data.length == 13)
					|| (isBinary && token.data.length == 34)) {
					// token.type = INTEGER; // um.. this wasnt really necessary but, okay.
				} else if ((this.consume('l') || this.consume('L'))
					|| (isHex && token.data.length >= 18)
					|| (isOctal && token.data.length == 24)
					|| (isBinary && token.data.length >= 66)) {
					// token.type = LONG;
				}
			}
			if (this.consume('d') || this.consume('D') || this.consume('f') || this.consume('F'))
				token.type = FLOAT;
			return token;
		}
		if (isAlpha(this.current) || this.current == '_' || this.current == '#') {
			while (isAlpha(this.current) || this.current == '_' || this.current == '#' || isAlphaNum(this.current)) {
				token.data += (this.nextChar());
			}
			this.identifyToken(token);
			return token;
		}
		if (this.current == '\'' || this.current == '\"') {
			var start = this.nextChar();

			while (this.current != start && this.notEOF()) {
				if (this.current == '\\')
					token.data += (this.nextChar());
				if (this.notEOF())
					token.data += (this.nextChar());
			}
			this.nextChar(); // skip start quote
			token.type = if (start == '\'') (CHARACTER) else (STRING);
			return token;
		}
		this.doBuffering = true;
		this.bufferString = "";
		/** operator symbols */
		if (this.consume('~')) {
			token.type = BITWISE_NOT;
		} else if (this.consume('|')) {
			token.type = if (this.consume('|')) (OR) else (SINGLE_OR);
		} else if (this.consume('&')) {
			token.type = if (!this.disableBitwiseShifts && this.consume('&')) (AND) else (SINGLE_AND);
		} else if (this.consume('!')) {
			token.type = if (this.consume('=')) (NOT_EQUALS) else (NOT);
		} else if (this.consume('^')) {
			token.type = if (this.consume('=')) (POWER_EQUALS) else (POWER);
		} else if (this.consume('\\')) {
			token.type = if (this.consume('=')) (SQUARE_ROOT_EQUALS) else (SQUARE_ROOT);
		} else if (this.consume('>')) {
			if (!this.disableBitwiseShifts && this.consume('>'))
				token.type = SHIFT_RIGHT;
			else if (this.consume('|'))
				token.type = if (this.consume('=')) (XOR_EQUALS) else (XOR);
			else
				token.type = if (this.consume('=')) (GREATER_EQUALS) else (GREATER);
		} else if (this.consume('<')) {
			if (!this.disableBitwiseShifts && this.consume('<'))
				token.type = SHIFT_LEFT;
			else
				token.type = if (this.consume('=')) (LESS_EQUALS) else (LESS);
		} else if (this.consume('=')) {
			token.type = if (this.consume('=')) (EQUALS_EQUALS) else (EQUALS);
		} else if (this.consume('+')) {
			if (this.consume('+'))
				token.type = PLUS_PLUS;
			else
				token.type = if (this.consume('=')) (PLUS_EQUALS) else (PLUS);
		} else if (this.consume('-')) {
			if (this.consume('-'))
				token.type = MINUS_MINUS;
			else
				token.type = if (this.consume('=')) (MINUS_EQUALS) else (MINUS);
		} else if (this.consume('/')) {
			token.type = if (this.consume('=')) (DIVIDE_EQUALS) else (DIVIDE);
		} else if (this.consume('*')) {
			token.type = if (this.consume('=')) (MULTIPLY_EQUALS) else (MULTIPLY);
		} else if (this.consume('%')) {
			token.type = if (this.consume('=')) (MODULO_EQUALS) else (MODULO);
		}
		/** parenthesis */
		else if (this.consume('(')) {
			token.type = LPAREN;
		} else if (this.consume(')')) {
			token.type = RPAREN;
		}
		/** braces */
		else if (this.consume('{')) {
			token.type = LBRACE;
		} else if (this.consume('}')) {
			token.type = RBRACE;
		}
		/** square brackets */
		else if (this.consume('[')) {
			token.type = LSQUARE;
		} else if (this.consume(']')) {
			token.type = RSQUARE;
		}
		/** other necessary evils */
		else if (this.consume(':')) {
			token.type = DOUBLE_DOT;
		} else if (this.consume(';')) {
			token.type = SEMICOLON;
		} else if (this.consume(',')) {
			token.type = COMMA;
		} else if (this.consume('.')) {
			token.type = DOT;
		} else if (this.consume('?')) {
			token.type = QUESTION_MARK;
		} else {
			this.nextChar();
		}
		this.doBuffering = false;
		token.data = this.bufferString + "";
		return token; /** return as whatever we ID'd as and thats it*/
	}

	function consumeWhitespace():Void /** should'va not required explicit typing but.. i guess i coded AshenC so badly it doesn't even do type inference properly*/ {
		while (this.notEOF() && isWhitespace(this.current)) {
			this.nextChar();
		}
		if (this.current == '/' && this.peek(1) == '/') {
			while (this.notEOF() && this.current != '\n')
				this.nextChar();
			this.consumeWhitespace();
		} else if (this.current == '/' && this.peek(1) == '*') {
			while (this.notEOF()) {
				this.nextChar();
				if (this.current == '*' && this.peek(1) == '/') {
					this.nextChar();
					this.nextChar();
					break;
				}
			}
			this.consumeWhitespace();
		}
	}

	function identifyToken(token:Token) {
		token.type = IDENTIFIER;
		switch (token.data) {
			case "true":
				token.type = KEYWORD_TRUE;
			case "false":
				token.type = KEYWORD_FALSE;
			case "null":
				token.type = KEYWORD_NULL;

			case "layout":
				token.type = KEYWORD_LAYOUT;
			case "import":
				token.type = KEYWORD_IMPORT;

			case "when":
				token.type = KEYWORD_WHEN;
			case "yields":
				token.type = KEYWORD_YIELDS;
			case "commission":
				token.type = KEYWORD_COMMISSION;
			case "settle":
				token.type = KEYWORD_SETTLE;

			case "in":
				token.type = KEYWORD_IN;
			case "out":
				token.type = KEYWORD_OUT;

			case "fx":
				token.type = KEYWORD_FX;
			case "class":
				token.type = KEYWORD_CLASS;

			case "let":
				token.type = KEYWORD_LET;
			case "state":
				token.type = KEYWORD_STATE;

			case "if":
				token.type = KEYWORD_IF;
			case "then":
				token.type = KEYWORD_THEN;
			case "while":
				token.type = KEYWORD_WHILE;
			case "do":
				token.type = KEYWORD_DO;
			case "else":
				token.type = KEYWORD_ELSE;

			case "return":
				token.type = KEYWORD_RETURN;
			case "break":
				token.type = KEYWORD_BREAK;
			case "continue":
				token.type = KEYWORD_CONTINUE;

			case "instanceof":
				token.type = KEYWORD_INSTANCEOF;
			case "as":
				token.type = KEYWORD_AS;
		}
	}
}
