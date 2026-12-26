package shinku.livesheet.lang;

import shinku.livesheet.component.Ast.HTMLNode;
import shinku.livesheet.lang.Lexer.Token;

typedef ParameterNode = {
	name:Token,
	type:TypeNode,
	defaultValue:Null<ScriptNode>
};

enum TypeNode {
	Namespaced(name:Token, type:Token);

	Basic(label:Token);
	Nullable(parent:TypeNode);
	Array(elementType:TypeNode);

	Generic(type:TypeNode, typeParameters:Array<TypeNode>);
}

enum ScriptNode {
	ComponentProgram(nodes:Array<HTMLNode>, liveSheetProgram:ScriptNode);
	Program(nodes:Array<ScriptNode>);

	Import(keyword:Token, target:String, boundName:Null<Token>);
	Layout(ofNamedType:Null<TypeNode>, namedMembers:Null<Array<ScriptNode>>, localPropsVar:Token);

	Scope(nodes:Array<ScriptNode>);
	VariableDec(keyword:Token, name:Token, type:Null<TypeNode>, value:Null<ScriptNode>);
	WithPromise(keyword:Token, expr:ScriptNode, thenToken:Token, targetName:Token, target:ScriptNode);
	IfNode(ky:Token, condition:ScriptNode, body:ScriptNode, elseBody:Null<ScriptNode>);
	WhileNode(ky:Token, condition:ScriptNode, body:ScriptNode, elseBody:Null<ScriptNode>);
	DoWhileNode(ky:Token, condition:ScriptNode, body:ScriptNode);
	ControlNode(ky:Token, expr:Null<ScriptNode>);

	Literal(value:Token);
	Unary(op:Token, operand:ScriptNode);
	Binary(left:ScriptNode, op:Token, right:ScriptNode);

	Commission(keyword:Token, promiseType:TypeNode, targetName:Token, body:ScriptNode);

	Access(parent:Null<ScriptNode>, memberName:Token);
	Call(tk:Token, parent:ScriptNode, parameters:Array<ScriptNode>);
	EffectDef(keyword:Token, arguments:Array<ParameterNode>, body:ScriptNode, returnType:Null<TypeNode>);

	Cast(keyword:Token, left:ScriptNode, targetType:TypeNode);
	Instanceof(keyword:Token, left:ScriptNode, targetType:TypeNode);

	SettledExpression(keyword:Token, expr:ScriptNode);
}
