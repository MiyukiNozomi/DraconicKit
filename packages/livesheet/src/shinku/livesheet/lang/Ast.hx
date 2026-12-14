package shinku.livesheet.lang;

import shinku.livesheet.lang.Lexer.Token;

enum TypeNode {
	Basic(label:Token);
	Nullable(parent:TypeNode);
	Array(elementType:TypeNode);
	Generic(target:Token, typeParameters:Array<TypeNode>);
}

enum ScriptNode {
	Program(nodes:Array<ScriptNode>);
	Literal(value:Token);
	Unary(op:Token, operand:ScriptNode);
	Binary(left:ScriptNode, op:Token, right:ScriptNode);

	Scope(nodes:Array<ScriptNode>);

	Access(parent:ScriptNode, memberName:Token);
	Call(parent:ScriptNode, parameters:Array<ScriptNode>);
	VariableDec(keyword:Token, name:Token, type:Null<TypeNode>, value:Null<ScriptNode>);

	IfNode(condition:ScriptNode, body:ScriptNode, elseBody:Null<ScriptNode>);
	WhileNode(condition:ScriptNode, body:ScriptNode, elseBody:Null<ScriptNode>);
}
