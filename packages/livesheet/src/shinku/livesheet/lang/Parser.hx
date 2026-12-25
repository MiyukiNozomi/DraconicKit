package shinku.livesheet.lang;

import haxe.Exception;
import shinku.livesheet.lang.Ast;
import shinku.livesheet.lang.Lexer.Token;
import shinku.livesheet.lang.Lexer.TokenType;

class Parser {
	var lexer:Lexer;
	var current:Token;

	var isLiveSheetComponent:Bool;

	final filename:String;

	public function new(filename:String, source:String, isLiveSheetComponent:Bool = false) {
		this.filename = filename;
		this.lexer = new Lexer(source);
		this.isLiveSheetComponent = isLiveSheetComponent;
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
		if (current.type == KEYWORD_LAYOUT) {
			if (!isLiveSheetComponent) {
				this.error("Cannot have a props layout outside of a component.");
			}

			final layout = this.next();
			var namedType = null;
			var members = [];
			if (this.consume(DOUBLE_DOT)) {
				namedType = parseType();
			} else {
				this.match([LPAREN], "Need parenthesis to form layout structure.");
				if (!this.consume(RPAREN)) {
					while (current.type != RPAREN && current.type != END_OF_FILE) {
						if (current.type == KEYWORD_LET || current.type == KEYWORD_STATE) {
							members.push(parseVariableDec(this.next()));
						} else {
							members.push(parseVariableDec(layout));
						}
						this.consume(COMMA);
					}
					this.match([RPAREN], "Mismatched layout structure parenthesis!");
				}
			}

			this.match([KEYWORD_IN], "Need 'in' here before a variable name.");
			var varName = this.match([IDENTIFIER], "Need a proper variable name to store props in!");

			return Layout(namedType, members, varName);
		}

		if (current.type == KEYWORD_IMPORT) {
			var ky = this.next();
			var path = "";

			do {
				path += this.match([IDENTIFIER], "Need a proper identifier to form a import path.").data;
				if (current.type == DOT)
					path += '.';
			} while (consume(DOT));

			var boundName = null;
			if (consume(KEYWORD_AS))
				boundName = this.match([IDENTIFIER], "Expected a proper variable name to bind this import to!");

			return Import(ky, path, boundName);
		}

		if (current.type == KEYWORD_LET || current.type == KEYWORD_STATE) {
			if (current.type == KEYWORD_STATE && !isLiveSheetComponent) {
				this.error("Cannot have a reactive state variable outside of a live sheet component.");
			}
			return parseVariableDec(this.next());
		}

		if (current.type == KEYWORD_IF || current.type == KEYWORD_WHILE) {
			var keyword = this.next();
			final hasParen = this.current.type == LPAREN;
			var condition = this.parseExpression();
			if (!hasParen)
				this.match([KEYWORD_THEN, KEYWORD_DO], "Need 'then' (or 'do') if the condition isnt within parenthesis.");
			var body = this.parseStatement();
			var elseNode = null;
			if (this.consume(KEYWORD_ELSE))
				elseNode = this.parseExpression();

			return if (keyword.type == KEYWORD_IF) IfNode(keyword, condition, body, elseNode) else WhileNode(keyword, condition, body, elseNode);
		}

		if (this.consume(KEYWORD_DO)) {
			var bodyNode = this.parseStatement();
			var ky = this.match([KEYWORD_WHILE], "Need a 'while' (do is only used for do-while loops when left out like that)");
			var condition = this.parseExpression();
			return DoWhileNode(ky, bodyNode, condition);
		}

		if (this.consume(LBRACE)) {
			var nodes = [];
			while (current.type != END_OF_FILE && current.type != RBRACE) {
				nodes.push(parseStatement());
				this.consume(SEMICOLON);
			}
			this.match([RBRACE], "Mismatched scope braces!");
			return Scope(nodes);
		}

		if (this.current.type == KEYWORD_WHEN) {
			final k = this.next();
			final expr = this.parseExpression();
			final thk = this.match([KEYWORD_THEN], "You must handle the outcome of the expression.");
			final targetName = this.match([IDENTIFIER], "Please provide a proper variable to handle the result of this promise.");
			return WithPromise(k, expr, thk, targetName, this.parseStatement());
		}
		return parseExpression(0, true);
	}

	function parseVariableDec(ky:Token, withoutExpr = false) {
		final name = this.match([IDENTIFIER], "Expected a proper variable name!");

		var type:Null<TypeNode> = null;
		var initValue:Null<ScriptNode> = null;

		if (this.consume(DOUBLE_DOT))
			type = this.parseType();

		if (!withoutExpr && this.consume(EQUALS))
			initValue = this.parseExpression();

		return VariableDec(ky, name, type, initValue);
	}

	function parseExpression(parentPrecedence = 0, atStatementLevel = false) {
		var left:ScriptNode;
		var unaryOperatorPrecedence = current.unaryPrecedence();
		if (unaryOperatorPrecedence != 0 && unaryOperatorPrecedence >= parentPrecedence) {
			var operatorType = next();
			var operand = parseExpression(unaryOperatorPrecedence);
			left = Unary(operatorType, operand);
		} else {
			left = parsePrimary();

			if (atStatementLevel) {
				switch (left) {
					case Access(null, vName):
						{
							var type = null;
							if (current.type == DOUBLE_DOT) {
								var doubleDot = this.next();
								type = this.parseType();
								if (current.type == EQUALS) {
									var n = this.next();
									return VariableDec(n, vName, type, this.parseExpression());
								} else {
									return VariableDec(doubleDot, vName, type, null);
								}
							} else if (current.type == EQUALS) {
								var n = this.next();
								return VariableDec(n, vName, null, this.parseExpression());
							}
						}
					default:
						{}
				}
			}
		}

		while (true) {
			var precedence = current.binaryPrecedence();

			if (precedence == 0 || precedence <= parentPrecedence)
				break;
			var op = next();

			if (op.type == KEYWORD_AS || op.type == KEYWORD_INSTANCEOF) {
				var type = this.parseType();
				left = if (op.type == KEYWORD_AS) Cast(op, left, type) else Instanceof(op, left, type);
				continue;
			}

			var right = parseExpression(precedence);
			left = Binary(left, op, right);
		}
		return left;
	}

	function parsePrimary():ScriptNode {
		return recursiveParsePrimary(this.parsePrimaryRaw());
	}

	function recursiveParsePrimary(target:ScriptNode) {
		if (this.consume(DOT)) {
			return recursiveParsePrimary(Access(target, this.match([IDENTIFIER], "Expected a valid variable name!")));
		}
		if (this.consume(LPAREN)) {
			var parameters = [];
			if (!this.consume(RPAREN)) {
				do {
					parameters.push(parseExpression());
				} while (this.consume(COMMA));
				this.match([RPAREN], "Expected a ) to end call!");
			}
			return recursiveParsePrimary(Call(target, parameters));
		}
		return target;
	}

	function parsePrimaryRaw():ScriptNode {
		if (this.current.type == KEYWORD_FX) {
			var keyword = this.next();
			this.match([LPAREN], "Need ( for an effect declaration.");
			var arguments = new Array<ParameterNode>();
			if (!this.consume(RPAREN)) {
				do {
					var name = this.match([IDENTIFIER], "Need a proper parameter name!");
					this.match([DOUBLE_DOT], "Parameters are mandated to have types.");
					var type = this.parseType();
					var defaultValue = null;

					if (this.consume(EQUALS))
						defaultValue = parseExpression();

					arguments.push({
						name: name,
						type: type,
						defaultValue: defaultValue
					});
				} while (this.consume(COMMA));
				this.match([RPAREN], "Mismatched parameter parenthesis!");
			}
			var body = parseStatement();

			return EffectDef(keyword, arguments, body);
		}
		if (this.current.type == KEYWORD_WITH) {
			final k = this.next();
			return Sync(k, this.parseExpression());
		}
		if (this.current.type == KEYWORD_PROCURE) {
			final k = this.next();
			final type = this.parseType();
			this.match([KEYWORD_AS], "Expected a name to bind this promise's resolve effect to!");
			final target = this.match([IDENTIFIER], "Expected a name to bind this promise's resolve effect to!");
			return Procure(k, type, target, this.parseStatement());
		}
		if (this.current.type == KEYWORD_IF) {
			final ky = this.next();
			final hasParen = this.current.type == LPAREN;
			var condition = this.parseExpression();
			if (!hasParen)
				this.match([KEYWORD_THEN], "Need 'then' if the condition isnt within parenthesis.");
			else
				this.consume(KEYWORD_THEN);

			var body = this.parseStatement();

			this.match([KEYWORD_ELSE], "Else mandatory when used in a If statement.");
			var elseNode = this.parseExpression();

			return IfNode(ky, condition, body, elseNode);
		}
		if (this.consume(LPAREN)) {
			final n = parseExpression();
			this.match([RPAREN], "Mismatched parenthesis!");
			return n;
		}
		if (this.current.type == IDENTIFIER) {
			return Access(null, this.next());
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
			return parseType(Basic(name));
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
