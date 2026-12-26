package shinku.livesheet.lang.analysis;

import shinku.livesheet.lang.analysis.TypedAst;

abstract class LiveSheetType {
	public final name:String;

	public function new(name:String) {
		this.name = name;
	}

	public function getProperties() {
		return new Array<LiveBinding>();
	}

	public function isCompatibleWith(liveSheetType:LiveSheetType) {
		return false;
	}

	public function isNumeric() {
		return Std.isOfType(this, IntType) || Std.isOfType(this, FloatType);
	}

	public static function getPriorityType(left:LiveSheetType, right:LiveSheetType):Null<LiveSheetType> {
		if (left.isCompatibleWith(right))
			return left;
		if (right.isCompatibleWith(left))
			return right;
		return null;
	}
}

class UnknownType extends LiveSheetType {
	public function new() {
		super("Unknown");
	}

	public override function isCompatibleWith(liveSheetType:LiveSheetType) {
		return true;
	}
}

class ModuleType extends LiveSheetType {
	var module:LiveSheetModule;

	public function new(liveSheetModule:LiveSheetModule) {
		super(liveSheetModule.resolvedName);
		this.module = liveSheetModule;
	}
}

class VoidType extends LiveSheetType {
	public function new() {
		super("Void");
	}

	public override function isCompatibleWith(liveSheetType:LiveSheetType) {
		return Std.isOfType(liveSheetType, VoidType);
	}
}

class BooleanType extends LiveSheetType {
	public function new() {
		super("Boolean");
	}

	public override function isCompatibleWith(liveSheetType:LiveSheetType) {
		return Std.isOfType(liveSheetType, BooleanType);
	}
}

class IntType extends LiveSheetType {
	public function new() {
		super("Int");
	}

	public override function isCompatibleWith(liveSheetType:LiveSheetType) {
		return Std.isOfType(liveSheetType, IntType);
	}
}

class FloatType extends LiveSheetType {
	public function new() {
		super("Float");
	}

	public override function isCompatibleWith(liveSheetType:LiveSheetType) {
		return Std.isOfType(liveSheetType, IntType) || Std.isOfType(liveSheetType, FloatType);
	}
}

class StringType extends LiveSheetType {
	public function new() {
		super("String");
	}

	public override function isCompatibleWith(liveSheetType:LiveSheetType) {
		return Std.isOfType(liveSheetType, StringType);
	}
}

class NullableType extends LiveSheetType {
	public var heldType(default, null):LiveSheetType;

	public function new(heldType:LiveSheetType) {
		super(heldType.name + "?");
		this.heldType = heldType;
	}

	public override function isCompatibleWith(liveSheetType:LiveSheetType) {
		var nb = Std.downcast(liveSheetType, NullableType);
		if (nb != null) {
			if (Std.isOfType(nb.heldType, UnknownType))
				return true;
			return this.heldType.isCompatibleWith(nb.heldType);
		}
		return true;
	}
}

// or function
class EffectType extends LiveSheetType {
	public var arguments:Array<TypedParameterNode>;
	public var returnType:LiveSheetType;

	public function new(arguments:Array<TypedParameterNode>, returnType:LiveSheetType) {
		super("fx ("
			+ arguments.map(v -> v.name.data + " : " + v.type.name + (if (v.defaultValue != null) ("?") else "")).join(", ")
			+ ") : "
			+ returnType.name);
		this.arguments = arguments;
		this.returnType = returnType;
	}
}
