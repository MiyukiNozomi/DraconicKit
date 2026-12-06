package esper.ability.vm;

import esper.ability.vm.EsperVM.EsperVMFault;

class EsperVMStack<T> {
	static final STACK_MAX_SIZE = 200;

	var container:Array<T>;

	public var pointer(default, null) = 0;

	public var baseline = 0;

	public var isEmpty(get, never):Bool;

	public var nullValue:T;

	public function new(nullValue:T) {
		this.container = new Array();
		this.container.resize(STACK_MAX_SIZE);
		this.nullValue = nullValue;
	}

	function get_isEmpty()
		return pointer == 0;

	public function returnToBaseline() {
		for (i in baseline...this.pointer)
			this.container[i] = nullValue;
		this.pointer = baseline;
	}

	public function debugPrint() {
		Sys.println("Stack: " + this.container.slice(0, pointer).map(v -> Std.string(v)).join(" "));
	}

	public function iterator() {
		final cpy = this.container.slice(0, pointer).map(v -> v);
		cpy.reverse();
		return cpy.iterator();
	}

	public function push(v:T) {
		if (pointer >= STACK_MAX_SIZE)
			throw new EsperVMFault("Stack overflow");
		this.container[pointer++] = v;
	}

	public function pop() {
		if (pointer <= baseline)
			throw new EsperVMFault("Stack underflow (baseline is " + baseline + ")");
		var v = this.container[--pointer];
		this.container[this.pointer] = nullValue;
		return v;
	}

	public function peek(dist:Int) {
		if (pointer - dist <= 0)
			throw new EsperVMFault("Stack underflow");
		return this.container[pointer - 1 - dist];
	}
}
