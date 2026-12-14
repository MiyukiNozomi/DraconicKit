package shinku.livesheet.component;

import shinku.livesheet.component.ComponentAst.Span;

enum Combinator {
	None; // first compound, no combinator
	Descendant; // a b
	Child; // a > b
	NextSibling; // a + b
	SubsequentSibling; // a ~ b
}

enum SimpleSelector {
	Tag(name:String); // div
	Universal; // *
	IdSel(name:String); // #id
	ClassSel(name:String); // .cls
	AttrSel(name:String, op:Null<String>, value:Null<String>); // [a^="b"]
	PseudoClass(name:String, argument:Null<String>); // :nth-child(2n+1)
	PseudoElement(name:String); // ::before
	Nesting; // &
	Percentage(value:Float); // keyframe selectors: 50%
}

typedef Compound = {
	var combinator:Combinator;
	var simples:Array<SimpleSelector>;
}

typedef ComplexSelector = Array<Compound>;

enum CssValue {
	Ident(name:String);
	Number(value:Float, unit:String);
	Str(value:String);
	Hash(value:String); // #fff
	Func(name:String, args:Array<CssValue>); // rgb(...), calc(...), url(...)
	Operator(op:String); // "," "/" and calc's + - *
	Raw(text:String); // anything unrecognized
}

enum Node {
	Comment(text:String, span:Span);

	/** Style rule; nested rules appear in `children`. */
	Rule(selectors:Array<ComplexSelector>, children:Array<Node>, span:Span);

	/** `property: value !important;` */
	Declaration(property:String, value:Array<CssValue>, important:Bool, span:Span);

	/** `@name prelude { ... }` or `@name prelude;` (block is null). Prelude stays raw. */
	AtRule(name:String, prelude:String, block:Null<Array<Node>>, span:Span);
}
