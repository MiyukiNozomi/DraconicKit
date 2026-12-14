import shinku.livesheet.lang.Parser;

class Test {
	static function main() {
		var p = new Parser("test", "
var d = 4;

var k : Int = 9;

4 + 2 * 6
");
		Sys.println(Std.string(p.parse()));
	}
}
