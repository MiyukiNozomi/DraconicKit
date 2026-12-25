package shinku.livesheet.lang;

import shinku.livesheet.lang.Lexer.Token;

typedef ParameterNode = {
	name:Token,
	type:TypeNode,
	defaultValue:Null<ScriptNode>
};

enum TypeNode {
	Basic(label:Token);
	Nullable(parent:TypeNode);
	Array(elementType:TypeNode);
	Generic(target:Token, typeParameters:Array<TypeNode>);
}

enum ScriptNode {
	Program(nodes:Array<ScriptNode>);

	Import(keyword:Token, target:String, boundName:Null<Token>);

	Layout(ofNamedType:Null<TypeNode>, namedMembers:Null<Array<ScriptNode>>, localPropsVar:Token);

	Literal(value:Token);
	Unary(op:Token, operand:ScriptNode);
	Binary(left:ScriptNode, op:Token, right:ScriptNode);

	Scope(nodes:Array<ScriptNode>);

	Commission(keyword:Token, outputType:TypeNode, targetName:Token, body:ScriptNode);

	Access(parent:ScriptNode, memberName:Token);
	Call(parent:ScriptNode, parameters:Array<ScriptNode>);

	VariableDec(keyword:Token, name:Token, type:Null<TypeNode>, value:Null<ScriptNode>);

	EffectDef(keyword:Token, arguments:Array<ParameterNode>, body:ScriptNode);

	Cast(keyword:Token, left:ScriptNode, targetType:TypeNode);
	Instanceof(keyword:Token, left:ScriptNode, targetType:TypeNode);

	SettledExpression(keyword:Token, expr:ScriptNode);
	WithPromise(keyword:Token, expr:ScriptNode, thenToken:Token, targetName:Token, target:ScriptNode);

	IfNode(ky:Token, condition:ScriptNode, body:ScriptNode, elseBody:Null<ScriptNode>);
	WhileNode(ky:Token, condition:ScriptNode, body:ScriptNode, elseBody:Null<ScriptNode>);
	DoWhileNode(ky:Token, condition:ScriptNode, body:ScriptNode);
}
