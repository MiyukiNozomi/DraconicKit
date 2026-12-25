import shinku.livesheet.lang.Parser;

class Test {
	static function main() {
		var p = new Parser("test", "

import shinku.livesheet.transitions;
import shinku.livesheet.interop as Interop;

 layout : PageProps in props;
 layout (
    x : Int
	y : Int
	let windowTitle : String
	state container : LiveSheet
 ) in windowInfo;

  state username = \"\"
  state password : String?


  onSubmit = fx () {
    let res = \"aaaa\";

	foo = if (true) 4 else 2;
  }

  when (banana) then foo {
	// wha
  };


  let foo = with fetch();

  procure Foo as resolve {
  }
", true);
		Sys.println(Std.string(p.parse()));
	}
}
