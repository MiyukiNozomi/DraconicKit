package esper.ability.vm;

import haxe.Exception;
import haxe.ds.StringMap;
import esper.ability.vm.Value;
import esper.ability.bytecode.Opcodes;
import esper.ability.compiler.Disassembler;
import esper.ability.bytecode.Opcodes.EsperChunk;

typedef CallFrame = {
	isStrict:Bool,
	ip:Int,
	entryStackSize:Int,
	func:JSFunction,
	bytecode:EsperChunk,
	closure:JSEnvironment
}

class EsperVMEnvironment {
	public var globals:StringMap<Binding>;
	public var rootEnv:JSEnvironment;

	public function new() {
		globals = new StringMap();
		this.rootEnv = new JSEnvironment();
	}

	public function setGlobal(vm:EsperVM, name:String, v:JSValue) {
		final existingBinding = this.globals.get(name);

		if (vm.frame.isStrict && existingBinding == null)
			throw new JSException("ReferenceError: " + name + " is not defined.");

		final binding = existingBinding ?? new Binding(name, true, Undefined);
		if (!binding.mutable) {
			if (vm.frame.isStrict)
				throw new JSException("TypeError: Assignment to constant variable");
			return;
		}

		binding.value = v;
		this.globals.set(name, binding);
	}

	public function getGlobal(name:String):JSValue {
		final binding = this.globals.get(name);
		if (binding == null)
			throw new JSException("ReferenceError: " + name + " is not defined.");
		if (binding.value == null)
			throw new JSException("ReferenceError: Cannot access " + name + " before initialization.");
		return binding.value;
	}
}

class EsperVM {
	public var stack:EsperVMStack<JSValue>;
	public var callStack:EsperVMStack<Null<CallFrame>>;
	public var frame(get, never):CallFrame;

	public var globalRealm:EsperVMEnvironment;
	public var realms:StringMap<EsperVMEnvironment>;

	public function new() {
		this.stack = new EsperVMStack(Null);
		this.callStack = new EsperVMStack(null);

		this.globalRealm = new EsperVMEnvironment();
		this.globalRealm.globals.set("undefined", new Binding("undefined", false, Undefined));

		this.realms = new StringMap();
	}

	public function interpret(raw:EsperChunk) {
		this.pushCallFrame(new JSFunction(Bytecode(raw, this.globalRealm.rootEnv)));

		try {
			while (!this.callStack.isEmpty) {
				this.interpretFrame();
			}
		} catch (err:EsperVMFault) {
			throw this.insertJSStack(err);
		}
	}

	// this is what a native function would call to push a frame
	public function pushCallFrame(func:JSFunction, ...arguments:JSValue) {
		if (!func.impl.match(Bytecode(_, _)))
			throw new EsperVMFault("Cannot make a frame for a native function.");

		for (v in arguments.toArray())
			this.stack.push(v);
		pushCallFrameWithStackArgs(func, arguments.length);
	}

	function pushCallFrameWithStackArgs(func:JSFunction, argcount:Int) {
		this.callStack.push(makeFrame(func, argcount));
	}

	function makeFrame(func:JSFunction, argcount:Int):CallFrame {
		return switch (func.impl) {
			case Bytecode(v, closure): ({
					isStrict: v.isStrictMode,
					ip: 0,
					entryStackSize: this.stack.pointer - argcount,
					func: func,
					bytecode: v,
					closure: closure
				});
			default: throw new EsperVMFault("Cannot make a frame for a native function.");
		};
	}

	// this is what a native function would call to then execute the call frame. return value on stack.
	public function interpretFrame() {
		var entryDepth = this.callStack.pointer;
		stack.baseline = frame.entryStackSize;

		while (true) {
			#if espervmtest
			this.stack.debugPrint();
			Disassembler.disassembleInstruction(this.frame.bytecode, this.frame.ip);
			#end
			final op:Opcodes = this.nextByte();
			switch (op) {
				case Nop:
				case Push:
					{
						final v = this.frame.bytecode.constants[nextInt()];
						this.stack.push(switch (v) {
							case JSValue(jsv): jsv;
							default:
								throw new EsperVMFault("Cannot use 'Push' for this value: " + Std.string(v));
						});
					}
				case PushUndefined:
					this.stack.push(Undefined);
				case PushNull:
					this.stack.push(Null);
				case PushTrue:
					this.stack.push(Boolean(true));
				case PushFalse:
					this.stack.push(Boolean(false));
				case Pop:
					this.stack.pop();

				case SetGlobal:
					final name = this.nextString();
					this.globalRealm.setGlobal(this, name, this.stack.pop());

				case GetGlobal:
					final name = this.nextString();
					this.stack.push(this.globalRealm.getGlobal(name));

				case DefineLocal:
					final id = this.nextInt();

				case Return:
					var returnValue = this.stack.pop();
					this.stack.returnToBaseline();
					this.callStack.pop();
					this.stack.push(returnValue);

					this.stack.baseline = !this.callStack.isEmpty ? this.frame.entryStackSize : 0;
					if (this.callStack.pointer < entryDepth)
						return;
				case EndOfFile:
					throw new EsperVMFault("Found EOF");
				default:
					throw new EsperVMFault("Opcode not implemented: " + AbstractEnumTools.toName(op));
			}
		}
	}

	function nextByte() {
		return this.frame.bytecode.bytes.get(this.frame.ip++);
	}

	function nextInt() {
		final r = this.frame.ip;
		this.frame.ip += 4;
		return this.frame.bytecode.bytes.getInt32(r);
	}

	function nextString() {
		final l = nextInt();
		final s = this.frame.bytecode.bytes.getString(this.frame.ip, l);
		this.frame.ip += l;
		return s;
	};

	function insertJSStack(err:Exception) {
		var callStack = new Array<haxe.CallStack.StackItem>();

		for (frame in this.callStack.iterator()) {
			if (frame == null) {
				callStack.push(CFunction);
				continue;
			}

			switch (frame.func.impl) {
				case Bytecode(v, _):
					callStack.push(FilePos(Method("JSWorld", v.funcName), v.filename, v.getLineAt(frame.ip)));
				case Native(_, pos):
					callStack.push(FilePos(Method(pos.className, pos.methodName), pos.fileName, pos.lineNumber));
			}
		}
		err.stack = callStack.concat(err.stack.asArray());
		return err;
	}

	function get_frame():CallFrame {
		var v = this.callStack.peek(0);
		if (v == null)
			throw new EsperVMFault("Frame is NULL!");
		return v;
	}
}

class EsperVMFault extends Exception {}
class JSException extends EsperVMFault {}
