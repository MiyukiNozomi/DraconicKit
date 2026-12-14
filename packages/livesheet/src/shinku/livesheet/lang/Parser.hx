package shinku.livesheet.lang;

import haxe.Exception;
import shinku.livesheet.lang.Ast;
import shinku.livesheet.lang.Lexer.Token;
import shinku.livesheet.lang.Lexer.TokenType;

class Parser {
	var lexer:Lexer;
	var current:Token;

	final filename:String;

	public function new(filename:String, source:String) {
		this.filename = filename;
		this.lexer = new Lexer(source);
		this.next();
	}

	function next() {
		var last = current;
		this.current = this.lexer.nextToken();
		return last;
	}

	function consume(ty:TokenType) {
		if (current.type == ty) {
			next();
			return true;
		}
		return false;
	}

	function error(msg:String) {
		throw new Exception('ParserError: $filename:${current.line}:${current.column}:error: $msg');
	}

	function match(types:Array<TokenType>, errorMessage:String) {
		for (ty in types) {
			if (current.type == ty)
				return next();
		}
		error(errorMessage);
		return next();
	}

	public function parse() {
		var nd = new Array<ScriptNode>();

		while (current.type != END_OF_FILE) {
			nd.push(parseStatement());
			this.consume(SEMICOLON);
		}

		return nd;
	}

	function parseStatement() {
		return parseExpression();
	}

	function parseExpression(parentPrecedence = 0) {
		var left:ScriptNode;
		var unaryOperatorPrecedence = current.unaryPrecedence();
		if (unaryOperatorPrecedence != 0 && unaryOperatorPrecedence >= parentPrecedence) {
			var operatorType = next();
			var operand = parseExpression(unaryOperatorPrecedence);
			left = Unary(operatorType, operand);
		} else {
			left = parsePrimary();
		}

		while (true) {
			var precedence = current.binaryPrecedence();
			if (precedence == 0 || precedence <= parentPrecedence)
				break;
			var op = next();
			var right = parseExpression(precedence);
			left = Binary(left, op, right);
		}
		return left;
	}

	function parsePrimary():ScriptNode {
		if (this.consume(LPAREN)) {
			final n = parseExpression();
			this.match([RPAREN], "Mismatched parenthesis!");
			return n;
		}
		if (current.type == KEYWORD_VAR || current.type == KEYWORD_FINAL || current.type == KEYWORD_STATE) {
			final ky = this.next();
			final name = this.match([IDENTIFIER], "Expected a proper variable name!");

			var type:Null<TypeNode> = null;
			var initValue:Null<ScriptNode> = null;

			if (this.consume(DOUBLE_DOT))
				type = this.parseType();

			if (this.consume(EQUALS))
				initValue = this.parseExpression();

			return VariableDec(ky, name, type, initValue);
		}
		return Literal(this.match([KEYWORD_TRUE, KEYWORD_FALSE, KEYWORD_NULL, INTEGER, FLOAT, STRING, CHARACTER], "Expected a valid literal!"));
	}

	function parseType(?parent:TypeNode):TypeNode {
		if (parent == null) {
			final name = this.match([IDENTIFIER], "Expected a proper type name!");
			if (this.consume(LESS)) {
				var typeParams = new Array();
				do {
					typeParams.push(parseType());
				} while (this.consume(COMMA));
				this.match([GREATER], "Mismatched template brackets!");
				return parseType(Generic(name, typeParams));
			}
			return Basic(name);
		} else {
			if (this.consume(QUESTION_MARK)) {
				return parseType(Nullable(parent));
			}
			if (this.consume(LSQUARE)) {
				this.match([RSQUARE], "Mismatched square brackets!");
				return parseType(Array(parent));
			}
			return parent;
		}
	}
}
