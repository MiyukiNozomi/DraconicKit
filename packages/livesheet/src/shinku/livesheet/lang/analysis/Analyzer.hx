package shinku.livesheet.lang.analysis;

import java.com.sun.org.apache.xalan.internal.xsltc.compiler.util.VoidType;
import shinku.livesheet.lang.analysis.Types;
import shinku.livesheet.lang.Ast.TypeNode;
import shinku.livesheet.lang.Lexer;
import haxe.Exception;
import haxe.io.Path;
import shinku.livesheet.lang.Ast.ScriptNode;
import shinku.livesheet.lang.Parser.LiveSheetParser;
import shinku.livesheet.lang.analysis.TypedAst;
import sys.FileSystem;

class LiveSheetWorld {
	public static var BINDING_COUNT = 0;
	public static var IMPORT_PATHS:Array<String> = [];
	public static var MODULES:Map<String, LiveSheetModule> = [];

	public static function resolveName(importName:String):Null<String> {
		for (imp in IMPORT_PATHS) {
			final component = Path.join([imp, importName + ".lsc"]);
			final script = Path.join([imp, importName + ".ls"]);
			final eC = FileSystem.exists(component);
			final eS = FileSystem.exists(script);

			trace("Attempted: ", component, " and ", script);

			if (eC && eS) {
				throw new Exception("Could not resolve import "
					+ importName
					+ " because there is both a component and a livesheet script in the same directory with the same name.");
			}

			if (eC)
				return component;
			if (eS)
				return script;
		}
		return null;
	}

	public static function resolve(pathname:String) {
		final name = resolveName(pathname);
		if (name != null) {
			final e = MODULES.get(pathname);
			if (e == null) {
				final program = LiveSheetAnalyzer.lsAnalyzeProgram(LiveSheetParser.parse(name), name);
				MODULES.set(name, program);
				return program;
			}
			return e;
		}
		return null; // does not exist.
	}
}

private class Analyzer {
	public var filename(default, null):String;
	// this local binding counter (for inside functions)
	public var bindingCount:Int;

	public var localBindings:Array<LiveBinding>;

	public var parent:Null<Analyzer>;

	public var isLiveSheetComponent:Bool;

	public var unnammedImports:Array<LiveSheetModule>;
	public var scopeDepth(default, null) = -1;

	public var insideEffect = false;
	public var isFixedReturnType = false;
	public var foundReturnStatementWithExpressions = false;
	public var currentReturnType:LiveSheetType = new UnknownType();

	public var loopNodeStack:Array<ScriptNode> = [];

	public function new(filename:String, ?isLiveSheetComponent:Bool, ?parent:Analyzer) {
		this.filename = filename;
		this.bindingCount = 0;
		this.localBindings = [];
		this.unnammedImports = [];
		this.isLiveSheetComponent = isLiveSheetComponent ?? (parent != null ? parent.isLiveSheetComponent : false);
		this.parent = parent;
	}

	public function addLocal(lc:LiveBinding) {
		lc.id = this.bindingCount++;
		lc.scopeDepth = this.scopeDepth;
		this.localBindings.push(lc);
	}

	public function openScope() {
		this.scopeDepth++;
	}

	public function closeScope() {
		this.scopeDepth--;
		this.localBindings = localBindings.filter(v -> v.scopeDepth < scopeDepth);
	}

	public function getLocal(name:Token):Null<LiveBinding> {
		for (lc in localBindings) {
			if (lc.name.data == name.data) {
				return lc;
			}
		}
		return null;
	}

	public function error(current:Token, msg:String) {
		return new Exception('AnalyzerError: $filename:${current.line}:${current.column}:error: $msg');
	}
}

class LiveSheetAnalyzer {
	public static function lsAnalyzeProgram(scriptNode:ScriptNode, resolvedName:String) {
		switch (scriptNode) {
			case Program(nodes):
				{
					var an = new Analyzer(resolvedName, false);
					var thisModule = new LiveSheetModule(resolvedName);

					LiveSheetWorld.MODULES.set(resolvedName, thisModule);

					for (nd in nodes)
						thisModule.program.push(lsAnalyzeStatement(nd, an));

					return thisModule;
				}
			default:
				throw new Exception("lsAnalyzeProgram did not receive a program");
		}
	}

	static function getOutputTypeOfNode(node:TypedScriptNode):LiveSheetType {
		return switch (node) {
			case Literal(_, outputType) | Unary(_, _, outputType) | Binary(_, _, _, _, outputType) | Access(_, _, _, outputType) | Call(_, _, outputType) |
				EffectDef(_, _, _, _, outputType) | Cast(_, _, _, outputType) | Instanceof(_, _, _, outputType) | SettledExpression(_, _, outputType):
				outputType;
			default:
				new UnknownType();
		}
	}

	static function lsAnalyzeStatement(scriptNode:ScriptNode, analyzer:Analyzer):TypedScriptNode {
		switch (scriptNode) {
			case Import(keyword, target, boundName):
				{
					var module = LiveSheetWorld.resolve(target);
					if (module == null) {
						throw analyzer.error(keyword, 'Could not locate module $target in any of the following import paths: ');
					}
					if (boundName != null) {
						var lc = new LiveBinding(boundName, new ModuleType(module), true);
						analyzer.addLocal(lc);
						return Import(keyword, lc, module);
					} else {
						analyzer.unnammedImports.push(module);
					}
					return Import(keyword, null, module);
				}
			// TODO: COMPONENT Layout
			case Scope(nds):
				{
					analyzer.openScope();
					var typedNodes = [];
					for (n in nds) {
						typedNodes.push(lsAnalyzeStatement(n, analyzer));
					}
					analyzer.closeScope();
					return Scope(typedNodes);
				}
			case VariableDec(keyword, name, type, value):
				{
					// TODO: Component: STATES
					var isImmutable = switch (keyword.type) {
						case KEYWORD_LET: true;
						default: false;
					};

					var existing = analyzer.getLocal(name);
					if (existing != null && analyzer.scopeDepth == existing.scopeDepth) {
						throw analyzer.error(name, 'Cannot redeclare a ${existing.isImmutable ? 'immutable' : 'variable'} ${name.data} in the same scope.');
					}

					var variableType:LiveSheetType = new UnknownType();
					var isFixedType = type != null;

					if (type != null) {
						variableType = analyzeType(type, analyzer);
					}

					var typedValue = null;
					if (value != null) {
						typedValue = lsAnalyzeExpression(value, analyzer);
						final vt = getOutputTypeOfNode(typedValue);

						if (!variableType.isCompatibleWith(vt)) {
							throw analyzer.error(name, 'Cannot declare a variable as a ${variableType.name} but assign it to a ${vt.name}');
						}

						if (!isFixedType) {
							variableType = vt;
						}
					}

					var lc = new LiveBinding(name, variableType, isImmutable);
					lc.isFixedType = isFixedType;
					analyzer.addLocal(lc);
					return VariableDec(keyword, lc, typedValue);
				}
			// TODO: WithPromise
			case IfNode(ky, condition, body, elseBody) | WhileNode(ky, condition, body, elseBody):
				{
					var isLoop = switch (scriptNode) {
						case IfNode(_, _, _, _): false;
						default: true;
					};

					if (isLoop)
						analyzer.loopNodeStack.push(scriptNode);

					var typedCondition = lsAnalyzeExpression(condition, analyzer);
					var ct = getOutputTypeOfNode(typedCondition);

					if (!Std.isOfType(ct, BooleanType))
						throw analyzer.error(ky, 'Expected a Boolean, but got an expression in this condition of type ${ct.name}');

					var typedBody = lsAnalyzeStatement(body, analyzer);
					var typedElse = null;

					if (elseBody != null)
						typedElse = lsAnalyzeStatement(elseBody, analyzer);

					if (isLoop)
						analyzer.loopNodeStack.pop();

					return if (isLoop) WhileNode(ky, typedCondition, typedBody, typedElse) else IfNode(ky, typedCondition, typedBody, typedElse);
				}
			case DoWhileNode(ky, condition, body):
				{
					analyzer.loopNodeStack.push(scriptNode);
					var typedBody = lsAnalyzeStatement(body, analyzer);

					var typedCondition = lsAnalyzeExpression(condition, analyzer);
					var ct = getOutputTypeOfNode(typedCondition);

					if (!Std.isOfType(ct, BooleanType))
						throw analyzer.error(ky, 'Expected a Boolean, but got an expression in this condition of type ${ct.name}');
					analyzer.loopNodeStack.pop();
					return DoWhileNode(ky, typedCondition, typedBody);
				}
			case ControlNode(ky, expr):
				{
					if (ky.type != KEYWORD_RETURN) {
						if (analyzer.loopNodeStack.length == 0) {
							throw analyzer.error(ky, 'Cannot use ${ky.data} outside of a loop.');
						}
						return ControlNode(ky, null);
					}

					var typedExpr = if (expr != null) lsAnalyzeExpression(expr, analyzer) else null;
					if (analyzer.insideEffect) {
						if (typedExpr == null
							&& (!Std.isOfType(analyzer.currentReturnType, UnknownType))
							&& (!Std.isOfType(analyzer.currentReturnType, VoidType))) {
							throw analyzer.error(ky, 'This return statement needs to return a value of type ${analyzer.currentReturnType.name}.');
						}

						if (typedExpr != null) {
							analyzer.foundReturnStatementWithExpressions = true;
							final ct = getOutputTypeOfNode(typedExpr);

							if (analyzer.isFixedReturnType) {
								if (!analyzer.currentReturnType.isCompatibleWith(ct)) {
									throw analyzer.error(ky,
										'This return statement cannot return a ${ct.name} when the effect needs to return a ${analyzer.currentReturnType.name}.');
								}
							} else {
								final v = LiveSheetType.getPriorityType(analyzer.currentReturnType, ct);
								if (v == null)
									throw analyzer.error(ky,
										'This return statement cannot return a ${ct.name} when the effect needs to return a ${analyzer.currentReturnType.name}.');
								analyzer.currentReturnType = v;
							}
						}
					}
					return ControlNode(ky, typedExpr);
				}
			default:
				return lsAnalyzeExpression(scriptNode, analyzer);
		}
	}

	static function lsAnalyzeExpression(scriptNode:ScriptNode, analyzer:Analyzer):TypedScriptNode {
		switch (scriptNode) {
			case Literal(n):
				{
					return Literal(n, switch (n.type) {
						case INTEGER: new IntType();
						case FLOAT: new FloatType();
						case STRING | CHARACTER:
							new StringType();
						case KEYWORD_TRUE | KEYWORD_FALSE:
							new BooleanType();
						case KEYWORD_NULL:
							new NullableType(new UnknownType());
						default:
							throw new Exception("Unrecognized Literal type: " + Std.string(n));
					});
				}
			case Unary(op, operand):
				{
					final typedOperand = lsAnalyzeExpression(operand, analyzer);
					final vt = getOutputTypeOfNode(typedOperand);

					if (op.type == NOT && !Std.isOfType(vt, BooleanType)) {
						throw analyzer.error(op, 'Cannot use \'!\' on a type of ${vt.name}, only booleans.');
					} else if (op.type == PLUS_PLUS || op.type == MINUS_MINUS) {
						switch (typedOperand) {
							case Access(_, _, binding, _): // ok
								if (binding.isImmutable) throw analyzer.error(op, 'Cannot use \'++\' or \'--\' on a immutable variable.');
							default:
								throw analyzer.error(op, 'Cannot use \'++\' or \'--\' outside of a property access');
						}
					} else if (!vt.isNumeric()) {
						throw analyzer.error(op, 'Cannot use unary \'${op.data}\' on a ${vt.name}');
					}

					return Unary(op, typedOperand, vt);
				}
			case Binary(left, op, right):
				{
					final leftOperand = lsAnalyzeExpression(left, analyzer);
					final rightOperand = lsAnalyzeExpression(right, analyzer);

					final leftType = getOutputTypeOfNode(leftOperand);
					final rightType = getOutputTypeOfNode(rightOperand);

					switch (op.type) {
						case AND | OR: {
								if (!Std.isOfType(leftType, BooleanType) || !Std.isOfType(rightType, BooleanType)) {
									throw analyzer.error(op, 'Cannot perform ${op.data} with ${leftType.name} and a ${rightType.name}, only booleans.');
								}
								return Binary(leftOperand, op, rightOperand, new BooleanType(), new BooleanType());
							}
						default:
							{
								var convergingType = LiveSheetType.getPriorityType(leftType, rightType);
								if (convergingType == null)
									throw analyzer.error(op, 'Incompatible types: ${leftType.name} ${op.data} ${rightType.name}');
								if (op.type != EQUALS && !convergingType.isNumeric())
									throw analyzer.error(op, 'Operator ${op.data} cannot be used with a ${leftType.name} and ${rightType.name}.');
								return Binary(leftOperand, op, rightOperand, convergingType, op.isBooleanOperation() ? new BooleanType() : convergingType);
							}
					}
				}
			// TODO: Commission
			case Access(parent, memberName):
				{
					if (parent != null) {
						var typedParent = lsAnalyzeExpression(parent, analyzer);
						var parentType = getOutputTypeOfNode(typedParent);
						var properties = parentType.getProperties();
						var property = properties.filter(v -> v.name.data == memberName.data)[0];

						if (property == null) {
							throw analyzer.error(memberName, 'No such property ${memberName.data} on type ${parentType.name}');
						}
						return Access(typedParent, memberName, property, property.type);
					} else {
						var lc = analyzer.getLocal(memberName);
						if (lc == null)
							throw analyzer.error(memberName, 'Undeclared local: ${memberName.data}.');
						return Access(null, memberName, lc, lc.type);
					}
				}
			case Call(token, parent, parameters):
				{
					final nullLiteral = Literal(new Token(KEYWORD_NULL, "", 0, 0, 0), new NullableType(new UnknownType()));

					final typedParent = lsAnalyzeExpression(parent, analyzer);
					final calleeType = getOutputTypeOfNode(typedParent);

					if (Std.isOfType(calleeType, UnknownType)) {
						final typedArgs = [for (p in parameters) lsAnalyzeExpression(p, analyzer)];
						return Call(typedParent, typedArgs, new UnknownType());
					}

					final effect = Std.downcast(calleeType, EffectType);
					if (effect == null)
						throw analyzer.error(token, 'Cannot call a value of type ${calleeType.name}');

					final params = effect.arguments;
					final allArgs = [for (p in parameters) lsAnalyzeExpression(p, analyzer)];
					final argTypes = [for (a in allArgs) getOutputTypeOfNode(a)];

					final matched:Array<TypedScriptNode> = [];
					var ai = 0;

					for (i in 0...params.length) {
						final param = params[i];

						if (ai >= allArgs.length) {
							if (param.defaultValue == null)
								throw analyzer.error(token, 'Missing required argument ${param.name.data}');
							matched.push(nullLiteral);
							continue;
						}

						final argType = argTypes[ai];
						final compatible = Std.isOfType(argType, UnknownType) || param.type.isCompatibleWith(argType);

						if (param.defaultValue != null) {
							var requiredAfter = 0;
							for (j in i + 1...params.length)
								if (params[j].defaultValue == null)
									requiredAfter++;

							final remainingArgs = allArgs.length - ai - 1;
							if (!compatible || remainingArgs < requiredAfter) {
								matched.push(param.defaultValue);
								continue;
							}
						} else if (!compatible) {
							throw analyzer.error(token, 'Argument ${param.name.data} expects a ${param.type.name} but got a ${argType.name}');
						}

						matched.push(allArgs[ai]);
						ai++;
					}

					if (ai < allArgs.length)
						throw analyzer.error(token, 'Expected at most ${params.length} arguments but got ${allArgs.length}');

					return Call(typedParent, matched, effect.returnType);
				}
			case EffectDef(keyword, arguments, body, retType):
				{
					var subAnalyzer = new Analyzer(analyzer.filename, analyzer.isLiveSheetComponent, analyzer);
					subAnalyzer.insideEffect = true;
					subAnalyzer.isFixedReturnType = retType != null;

					var typedArguments = new Array<TypedParameterNode>();

					for (arg in arguments) {
						typedArguments.push({
							name: arg.name,
							type: analyzeType(arg.type, subAnalyzer),
							defaultValue: if (arg.defaultValue != null) lsAnalyzeExpression(arg.defaultValue, subAnalyzer) else null
						});
					}

					var typedReturnType = if (retType != null) analyzeType(retType, subAnalyzer) else new UnknownType();
					subAnalyzer.currentReturnType = typedReturnType;

					var typedBody = lsAnalyzeStatement(body, subAnalyzer);

					if (!subAnalyzer.foundReturnStatementWithExpressions) {
						subAnalyzer.currentReturnType = new VoidType();
					}

					return EffectDef(keyword, typedArguments, typedBody, subAnalyzer.currentReturnType,
						new EffectType(typedArguments, subAnalyzer.currentReturnType));
				}

			// TODO: Cast, Instanceof and SettledExpression
			default:
				throw new Exception("Unrecognized Node: " + Std.string(scriptNode));
		}
	}

	static function analyzeType(type:TypeNode, analyzer:Analyzer):LiveSheetType {
		// TODO namespaced types

		switch (type) {
			case Basic(label):
				{
					switch (label.data) {
						case "Void":
							return new VoidType();
						case "Int":
							return new IntType();
						case "Float":
							return new FloatType();
						case "String":
							return new StringType();
						case "Bool" | "Boolean":
							return new BooleanType();
						default:
					}
					throw analyzer.error(label, 'Unrecognized type: ${label.data}, did you forget to import something?');
				}
			case Nullable(parent):
				return new NullableType(analyzeType(parent, analyzer));
			default:
				throw new Exception("Type not implemented: " + Std.string(type));
		}
	}
}
