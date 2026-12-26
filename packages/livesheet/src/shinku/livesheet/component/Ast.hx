package shinku.livesheet.component;

typedef Span = {
	var start:Int;
	var end:Int;
}

enum AttrValue {
	/** `<input disabled>` */
	NoValue;

	/** `class="foo"` */
	Literal(value:String);

	/** `value={expr}` */
	Expr(code:String);

	/** `class="a {b} c"` */
	Concat(parts:Array<AttrPart>);
}

enum AttrPart {
	Chunk(text:String);
	Code(code:String);
}

enum DirectiveKind {
	On; // on:click
	Bind; // bind:value
	ClassDirective; // class:active
	StyleDirective; // style:color
	Use; // use:action
	Transition; // transition:fade
	In; // in:fly
	Out; // out:fade
	Animate; // animate:flip
	Let; // let:item
}

enum Attribute {
	/** `name="x"`, `name={expr}`, or shorthand `{name}` (value is Expr(name)) */
	Plain(name:String, value:AttrValue, span:Span);

	/** `on:click|once={handler}` gives kind On, name "click", modifiers ["once"] */
	Directive(kind:DirectiveKind, name:String, modifiers:Array<String>, value:AttrValue, span:Span);

	/** `{...props}` */
	Spread(code:String, span:Span);
}

typedef Branch = {
	var binding:Null<String>;
	var body:Array<HTMLNode>;
}

enum HTMLNode {
	Doctype(value:String, span:Span);
	Text(value:String, span:Span);
	Comment(value:String, span:Span);

	/** `{expr}` */
	Interpolation(code:String, span:Span);

	/** Any element, including `svelte:*` and components. Void elements have no children. */
	Element(tag:String, attributes:Array<Attribute>, children:Array<HTMLNode>, selfClosing:Bool, span:Span);

	/** `<script>` body kept raw */
	Script(attributes:Array<Attribute>, code:String, span:Span);

	/** `<style>` body kept raw; feed `code` to css.Parser */
	Style(attributes:Array<Attribute>, code:String, span:Span);

	/** `{#if}` / `{:else if}` chains nest in `alternate` */
	If(test:String, consequent:Array<HTMLNode>, alternate:Null<Array<HTMLNode>>, span:Span);

	/** `{#each expr as context, index (key)}` */
	Each(expr:String, context:Null<String>, index:Null<String>, key:Null<String>, body:Array<HTMLNode>, fallback:Null<Array<HTMLNode>>, span:Span);

	/** `{#await}` with optional pending, then, and catch branches */
	Await(expr:String, pending:Null<Array<HTMLNode>>, then:Null<Branch>, catchBranch:Null<Branch>, span:Span);

	/** `{#key expr}` */
	Key(expr:String, body:Array<HTMLNode>, span:Span);

	/** `{#snippet name(params)}` */
	Snippet(name:String, params:String, body:Array<HTMLNode>, span:Span);

	/** `{@html expr}` */
	HtmlTag(code:String, span:Span);

	/** `{@debug a, b}` */
	DebugTag(identifiers:Array<String>, span:Span);

	/** `{@const declaration}` */
	ConstTag(declaration:String, span:Span);

	/** `{@render expr}` */
	RenderTag(code:String, span:Span);

	/** `{@attach expr}` */
	AttachTag(code:String, span:Span);
}
