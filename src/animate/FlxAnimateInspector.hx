package animate;

import animate.FlxAnimateJson;

using StringTools;

typedef FlxAnimateInfo =
{
	var name:String;
	var frames:Int;
	var frameRate:Float;
	var labels:Array<String>;
	var symbols:Array<String>;
	var missing:Array<String>;
	var pictures:Array<String>;
}

class FlxAnimateInspector
{
	public static function inspect(animation:String, ?readLibrary:String->Null<String>):Null<FlxAnimateInfo>
	{
		final data:Dynamic = parse(animation);
		if (data == null)
			return null;
		final json:AnimationJson = cast data;
		if (json.AN == null || json.AN.TL == null)
			return null;

		final info:FlxAnimateInfo = {name: json.AN.SN ?? json.AN.N ?? "", frames: 0, frameRate: json.MD == null ? 24 : json.MD.FRT, labels: [], symbols: [], missing: [], pictures: []};
		final used:Array<String> = [];
		final dictionary:Null<Array<Dynamic>> = field(field(data, ["SD", "SYMBOL_DICTIONARY"]), ["S", "Symbols"]);
		if (dictionary != null)
			for (symbol in dictionary)
			{
				final name:Null<String> = field(symbol, ["SN", "SYMBOL_name"]);
				if (name != null)
					info.symbols.push(name);
				read(field(symbol, ["TL", "TIMELINE"]), used, info.pictures, null);
			}

		info.frames = read(field(field(data, ["AN", "ANIMATION"]), ["TL", "TIMELINE"]), used, info.pictures, info.labels);

		var i:Int = 0;
		while (i < used.length)
		{
			final name:String = used[i++];
			if (info.symbols.contains(name))
				continue;
			final text:Null<String> = readLibrary == null ? null : readLibrary(name);
			final symbol:Dynamic = text == null ? null : parse(text);
			if (symbol == null)
			{
				info.missing.push(name);
				continue;
			}
			info.symbols.push(name);
			read(symbol.L == null && symbol.LAYERS == null ? field(symbol, ["TL", "TIMELINE"]) : symbol, used, info.pictures, null);
		}
		return info;
	}

	static function parse(text:String):Dynamic
	{
		return try haxe.Json.parse(text.replace(String.fromCharCode(0xFEFF), "")) catch (_:Dynamic) null;
	}

	static function field(object:Dynamic, names:Array<String>):Dynamic
	{
		if (object == null)
			return null;
		for (name in names)
		{
			final value:Dynamic = Reflect.field(object, name);
			if (value != null)
				return value;
		}
		return null;
	}

	static function read(timeline:Dynamic, used:Array<String>, pictures:Array<String>, labels:Null<Array<String>>):Int
	{
		final layers:Null<Array<Dynamic>> = field(timeline, ["L", "LAYERS"]);
		if (layers == null)
			return 0;
		var length:Int = 0;
		for (layer in layers)
		{
			final frames:Null<Array<Dynamic>> = field(layer, ["FR", "Frames"]);
			if (frames == null)
				continue;
			for (frame in frames)
			{
				final start:Int = field(frame, ["I", "index"]) ?? 0;
				final duration:Int = field(frame, ["DU", "duration"]) ?? 1;
				if (start + duration > length)
					length = start + duration;
				final label:Null<String> = field(frame, ["N", "name"]);
				if (labels != null && label != null && label != "" && !labels.contains(label))
					labels.push(label);
				final elements:Null<Array<Dynamic>> = field(frame, ["E", "elements"]);
				if (elements == null)
					continue;
				for (element in elements)
				{
					final symbol:Null<String> = field(field(element, ["SI", "SYMBOL_Instance"]), ["SN", "SYMBOL_name"]);
					if (symbol != null && !used.contains(symbol))
						used.push(symbol);
					final picture:Null<String> = field(field(element, ["ASI", "ATLAS_SPRITE_instance"]), ["N", "name"]);
					if (picture != null && !pictures.contains(picture))
						pictures.push(picture);
				}
			}
		}
		return length;
	}
}
