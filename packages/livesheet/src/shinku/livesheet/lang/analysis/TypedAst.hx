package shinku.livesheet.lang.analysis;

import shinku.livesheet.lang.Lexer.Token;
import shinku.livesheet.lang.analysis.Types;

class LiveBinding {
	public var name(default, null):Token;
	public var type(default, default):LiveSheetType;

	public var isImmutable:Bool;
	public var isFixedType:Bool;
	public var scopeDepth:Int;
	public var id:Int;

	public function new(name:Token, type:LiveSheetType, isImmutable) {
		this.name = name;
		this.type = type;
		this.isImmutable = isImmutable;
		this.isFixedType = false;

		this.id = id = 0;
		this.scopeDepth = 0;
	}
}

class LiveSheetModule {
	public final resolvedName:String;
	public var program:Array<TypedScriptNode>;

	public var toplevelExportedMembers:Array<LiveBinding>;
	public var toplevelExportedTypes:Map<String, LiveSheetType>;

	public function new(resolvedName) {
		this.program = [];
		this.resolvedName = resolvedName;
		this.toplevelExportedMembers = [];
		this.toplevelExportedTypes = [];
	}
}

typedef TypedParameterNode = {
	name:Token,
	type:LiveSheetType,
	defaultValue:Null<TypedScriptNode>
};

enum TypedScriptNode {
	Import(keyword:Token, boundBinding:Null<LiveBinding>, targetModule:LiveSheetModule);
	Layout(ofNamedType:Null<LiveSheetType>, namedMembers:Null<Array<TypedScriptNode>>, localPropsVar:Token);

	Scope(nodes:Array<TypedScriptNode>);
	VariableDec(keyword:Token, lc:LiveBinding, initValue:Null<TypedScriptNode>);
	WithPromise(keyword:Token, expr:TypedScriptNode, thenToken:Token, targetName:Token, target:TypedScriptNode);
	IfNode(ky:Token, condition:TypedScriptNode, body:TypedScriptNode, elseBody:Null<TypedScriptNode>);
	WhileNode(ky:Token, condition:TypedScriptNode, body:TypedScriptNode, elseBody:Null<TypedScriptNode>);
	DoWhileNode(ky:Token, condition:TypedScriptNode, body:TypedScriptNode);
	ControlNode(ky:Token, expr:Null<TypedScriptNode>);

	Literal(value:Token, outputType:LiveSheetType);
	Unary(op:Token, operand:TypedScriptNode, outputType:LiveSheetType);
	Binary(left:TypedScriptNode, op:Token, right:TypedScriptNode, convergingType:LiveSheetType, outputType:LiveSheetType);

	Commission(keyword:Token, promiseType:LiveSheetType, targetName:Token, body:TypedScriptNode, outputType:LiveSheetType);

	Access(parent:Null<TypedScriptNode>, memberName:Token, binding:LiveBinding, outputType:LiveSheetType);
	Call(parent:TypedScriptNode, parameters:Array<TypedScriptNode>, outputType:LiveSheetType);
	EffectDef(keyword:Token, arguments:Array<TypedParameterNode>, body:TypedScriptNode, returnType:LiveSheetType, outputType:LiveSheetType);

	Cast(keyword:Token, left:TypedScriptNode, targetType:LiveSheetType, outputType:LiveSheetType);
	Instanceof(keyword:Token, left:TypedScriptNode, targetType:LiveSheetType, outputType:LiveSheetType);

	SettledExpression(keyword:Token, expr:TypedScriptNode, outputType:LiveSheetType);
}
