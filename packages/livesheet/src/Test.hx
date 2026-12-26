import haxe.Exception;
import shinku.livesheet.lang.analysis.Analyzer;

class Test {
	static function main() {
		LiveSheetWorld.IMPORT_PATHS = ["./", "./packages/livesheet/tests/"];
		var program = LiveSheetWorld.resolve("testMain");

		if (program == null)
			throw new Exception("Couldnt find testMain.ls!");

		trace(Std.string(program.program));
	}
}
