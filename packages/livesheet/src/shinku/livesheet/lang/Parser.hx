package shinku.livesheet.lang;

import sys.io.File;
import haxe.Exception;
import shinku.livesheet.lang.Ast;
import shinku.livesheet.lang.Lexer.Token;
import shinku.livesheet.lang.Lexer.TokenType;

class LiveSheetParser {
	public static function parse(resolvedName:String):ScriptNode {
		final isComponent = StringTools.endsWith(resolvedName, ".lsc");

		// TODO: component.

		return Program(new ScriptParser(resolvedName, File.getContent(resolvedName), false).parse());
	}
}

class ScriptParser {
	var lexer:Lexer;
	var current:Token;

	var isLiveSheetComponent:Bool;

	final filename:String;

	public function new(filename:String, source:String, isLiveSheetComponent:Bool = false) {
		this.filename = filename;
		this.lexer = new Lexer(source);
		this.isLiveSheetComponent = isLiveSheetComponent;
		this.current = new Token(INVALID, "", 0, 0, 0);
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
		return next(); // stfu null safety!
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
				this.error("A props layout has no business abroad outside a component.");
			}

			final layout = this.next();
			var namedType = null;
			var members = [];
			if (this.consume(DOUBLE_DOT)) {
				namedType = parseType();
			} else {
				this.match([LPAREN], "Kindly supply parentheses to shape the layout structure.");
				if (!this.consume(RPAREN)) {
					while (current.type != RPAREN && current.type != END_OF_FILE) {
						if (current.type == KEYWORD_LET || current.type == KEYWORD_STATE) {
							members.push(parseVariableDec(this.next()));
						} else {
							members.push(parseVariableDec(layout));
						}
						this.consume(COMMA);
					}
					this.match([RPAREN], "An unclosed parenthesis mars the layout structure.");
				}
			}

			this.match([KEYWORD_IN], "The particle 'in' is required here before a variable name.");
			var varName = this.match([IDENTIFIER], "Pray provide a proper variable name to house the props.");

			return Layout(namedType, members, varName);
		}

		if (current.type == KEYWORD_IMPORT) {
			var ky = this.next();
			var path = "";

			do {
				path += this.match([IDENTIFIER], "A proper identifier is wanted to form an import path.").data;
				if (current.type == DOT)
					path += '.';
			} while (consume(DOT));

			var boundName = null;
			if (this.consume(KEYWORD_AS))
				boundName = this.match([IDENTIFIER], "Expected a proper variable name to which this import may be bound.");

			return Import(ky, path, boundName);
		}

		if (current.type == KEYWORD_LET || current.type == KEYWORD_STATE) {
			if (current.type == KEYWORD_STATE && !isLiveSheetComponent) {
				this.error("A reactive state variable may not reside outside a live sheet component.");
			}
			return parseVariableDec(this.next());
		}

		if (current.type == KEYWORD_IF || current.type == KEYWORD_WHILE) {
			var keyword = this.next();
			final hasParen = this.current.type == LPAREN;
			var condition = this.parseExpression();
			if (!hasParen)
				this.match([KEYWORD_THEN, KEYWORD_DO], "Supply 'then' (or 'do') when the condition is left unparenthesised.");
			var body = this.parseStatement();
			var elseNode = null;
			if (this.consume(KEYWORD_ELSE))
				elseNode = this.parseStatement();

			return if (keyword.type == KEYWORD_IF) IfNode(keyword, condition, body, elseNode) else WhileNode(keyword, condition, body, elseNode);
		}

		if (this.consume(KEYWORD_DO)) {
			var bodyNode = this.parseStatement();
			var ky = this.match([KEYWORD_WHILE], "A 'while' clause is wanting—'do' serves only a do-while loop when left so.");
			var condition = this.parseExpression();
			return DoWhileNode(ky, bodyNode, condition);
		}

		if (this.consume(LBRACE)) {
			var nodes = [];
			while (current.type != END_OF_FILE && current.type != RBRACE) {
				nodes.push(parseStatement());
				this.consume(SEMICOLON);
			}
			this.match([RBRACE], "The enclosing braces do not match in proper order.");
			return Scope(nodes);
		}
		if (this.current.type == KEYWORD_CONTINUE || this.current.type == KEYWORD_BREAK)
			return ControlNode(this.next(), null);
		if (this.current.type == KEYWORD_RETURN) {
			final ky = this.next();

			var expr = null;
			if (current.line == ky.line && current.type != SEMICOLON) {
				expr = this.parseExpression();
			}

			return ControlNode(ky, expr);
		}

		if (this.current.type == KEYWORD_WHEN) {
			final k = this.next();
			final expr = this.parseExpression();
			final thk = this.match([KEYWORD_YIELDS], "One must answer for the outcome of the expression.");
			final targetName = this.match([IDENTIFIER], "Pray furnish a proper variable to receive this promise.");
			return WithPromise(k, expr, thk, targetName, this.parseStatement());
		}
		return parseExpression(0, true);
	}

	function parseVariableDec(ky:Token, withoutExpr = false) {
		final name = this.match([IDENTIFIER], "Expected a proper variable name, if you please.");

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
			return recursiveParsePrimary(Access(target, this.match([IDENTIFIER], "Expected a lawful variable name.")));
		}
		if (this.current.type == LPAREN) {
			final ky = this.next();
			var parameters = [];
			if (!this.consume(RPAREN)) {
				do {
					parameters.push(parseExpression());
				} while (this.consume(COMMA));
				this.match([RPAREN], "Expected a closing ')' to conclude the call.");
			}
			return recursiveParsePrimary(Call(ky, target, parameters));
		}
		return target;
	}

	function parsePrimaryRaw():ScriptNode {
		if (this.current.type == KEYWORD_FX) {
			var keyword = this.next();
			this.match([LPAREN], "An opening '(' is required for an effect declaration.");
			var arguments = new Array<ParameterNode>();
			if (!this.consume(RPAREN)) {
				do {
					var name = this.match([IDENTIFIER], "Pray supply a proper parameter name.");
					this.match([DOUBLE_DOT], "All parameters are strictly mandated to bear types.");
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
				this.match([RPAREN], "The parameter parentheses are ill-matched.");
			}
			var type = null;
			if (this.consume(DOUBLE_DOT)) {
				type = parseType();
			}
			var body = parseStatement();

			return EffectDef(keyword, arguments, body, type);
		}
		if (this.current.type == KEYWORD_SETTLE) {
			final k = this.next();
			return SettledExpression(k, this.parseExpression());
		}
		if (this.current.type == KEYWORD_COMMISSION) {
			final k = this.next();
			final type = this.parseType();
			this.match([KEYWORD_AS], "Expected a name to which this promise's resolved effect may be bound.");
			final target = this.match([IDENTIFIER], "Expected a name to which this promise's resolved effect may be bound.");
			return Commission(k, type, target, this.parseStatement());
		}
		if (this.current.type == KEYWORD_IF) {
			final ky = this.next();
			final hasParen = this.current.type == LPAREN;
			var condition = this.parseExpression();
			if (!hasParen)
				this.match([KEYWORD_THEN], "Supply 'then' when the condition is left unparenthesised.");
			else
				this.consume(KEYWORD_THEN);

			var body = this.parseStatement();

			this.match([KEYWORD_ELSE], "An 'else' branch is mandatory in an 'if' expression.");
			var elseNode = this.parseExpression();

			return IfNode(ky, condition, body, elseNode);
		}
		if (this.consume(LPAREN)) {
			final n = parseExpression();
			this.match([RPAREN], "The parentheses do not pair.");
			return n;
		}
		if (this.current.type == IDENTIFIER) {
			return Access(null, this.next());
		}
		return Literal(this.match([KEYWORD_TRUE, KEYWORD_FALSE, KEYWORD_NULL, INTEGER, FLOAT, STRING, CHARACTER], "Expected a proper literal value."));
	}

	function parseType(?parent:TypeNode):TypeNode {
		if (parent == null) {
			var name = this.match([IDENTIFIER], "Expected a proper type name.");
			var basicType;
			if (this.consume(DOT)) {
				final trueName = this.match([IDENTIFIER], "Expected a proper type name.");
				basicType = Namespaced(name, trueName);
			} else {
				basicType = Basic(name);
			}

			if (this.consume(LESS)) {
				var typeParams = new Array();
				do {
					typeParams.push(parseType());
				} while (this.consume(COMMA));
				this.match([GREATER], "The template brackets are ill-matched.");
				return parseType(Generic(basicType, typeParams));
			}
			return parseType(basicType);
		} else {
			if (this.consume(QUESTION_MARK)) {
				return parseType(Nullable(parent));
			}
			if (this.consume(LSQUARE)) {
				this.match([RSQUARE], "The square brackets are ill-matched.");
				return parseType(Array(parent));
			}
			return parent;
		}
	}
}
