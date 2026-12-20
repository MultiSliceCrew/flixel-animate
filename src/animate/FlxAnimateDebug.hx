package animate;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.math.FlxRect;
import flixel.util.FlxColor;
import haxe.ds.ObjectMap;
import openfl.display.Sprite;
import openfl.text.TextField;
import openfl.text.TextFormat;

/**
 * Shows how a Texture Atlas sprite is built while the game runs, in release builds too:
 * the box of every drawn limb, the box and pivot of every symbol, and their names.
 * Only works with tile rendering (every target except Flash). Sprites drawn through a render texture are not shown.
 *
 * ```haxe
 * FlxAnimateDebug.watch(boyfriend);
 * FlxAnimateDebug.showNames = true;
 * trace(FlxAnimateDebug.report(boyfriend));
 * ```
 */
@:access(flixel.FlxCamera)
@:access(animate.FlxAnimate)
class FlxAnimateDebug
{
	/**
	 * Draw the box of every limb (atlas piece).
	 */
	public static var showLimbs:Bool = true;

	/**
	 * Draw the box of every symbol.
	 */
	public static var showSymbols:Bool = true;

	/**
	 * Draw the transformation point of every symbol.
	 */
	public static var showPivots:Bool = true;

	/**
	 * Write the limb and symbol names next to their boxes.
	 */
	public static var showNames:Bool = false;

	public static var limbColor:FlxColor = 0xFF3FA9F5;
	public static var symbolColor:FlxColor = 0xFFFF9F1C;
	public static var pivotColor:FlxColor = FlxColor.WHITE;

	static final watched:Array<FlxAnimate> = [];
	static final records:ObjectMap<FlxCamera, Array<DebugRecord>> = new ObjectMap();
	static final pool:Array<DebugRecord> = [];
	static final layers:ObjectMap<FlxCamera, DebugLayer> = new ObjectMap();
	static var hooked:Bool = false;

	/**
	 * Starts showing the pieces of a sprite.
	 */
	public static function watch(sprite:FlxAnimate):Void
	{
		if (sprite == null || sprite.debugWatched)
			return;
		sprite.debugWatched = true;
		watched.push(sprite);
		hook();
	}

	/**
	 * Stops showing the pieces of a sprite.
	 */
	public static function unwatch(sprite:FlxAnimate):Void
	{
		if (sprite == null)
			return;
		sprite.debugWatched = false;
		watched.remove(sprite);
	}

	/**
	 * Stops showing every sprite.
	 */
	public static function unwatchAll():Void
	{
		for (sprite in watched)
			sprite.debugWatched = false;
		watched.resize(0);
		clearRecords();
	}

	/**
	 * Whether a sprite is being shown.
	 */
	public static inline function isWatching(sprite:FlxAnimate):Bool
	{
		return sprite.debugWatched;
	}

	/**
	 * A few lines about what a sprite drew last frame: animation, frame, label, limbs drawn,
	 * symbols skipped by culling and how it was drawn.
	 */
	public static function report(sprite:FlxAnimate):String
	{
		if (sprite == null)
			return "No sprite";
		if (!sprite.isAnimate)
			return "Not drawing a Texture Atlas";
		final anim = sprite.anim;
		final lines:Array<String> = [];
		lines.push('Animation: ${anim.name ?? "none"} frame ${anim.frameIndex}/${anim.numFrames}');
		final label = anim.currentFrameLabel;
		if (label != null && label.length > 0)
			lines.push('Frame label: $label');
		lines.push('Limbs drawn: ${sprite.limbDraws}');
		if (sprite.cullSymbols)
			lines.push('Symbols culled: ${sprite.culledSymbols}');
		final mode = #if !flash sprite.isBaked && sprite.useBaked ? "baked" : #end (sprite.useRenderTexture ? "render texture when needed" : "direct");
		lines.push('Drawing: $mode');
		if (sprite.isBlending)
			lines.push('Crossfading: ${Math.round(sprite.blendProgress * 100)}%');
		return lines.join("\n");
	}

	@:allow(animate.internal.elements.AtlasInstance)
	static function recordLimb(camera:FlxCamera, bounds:FlxRect, name:String):Void
	{
		if (!showLimbs)
			return;
		final record = take(camera);
		record.symbol = false;
		record.rect.copyFrom(bounds);
		record.name = name;
	}

	@:allow(animate.internal.elements.SymbolInstance)
	static function recordSymbol(camera:FlxCamera, bounds:FlxRect, name:String, pivotX:Float, pivotY:Float):Void
	{
		if (!showSymbols && !showPivots)
			return;
		final record = take(camera);
		record.symbol = true;
		record.rect.copyFrom(bounds);
		record.name = name;
		record.pivotX = pivotX;
		record.pivotY = pivotY;
	}

	static function take(camera:FlxCamera):DebugRecord
	{
		var list = records.get(camera);
		if (list == null)
		{
			list = [];
			records.set(camera, list);
		}
		final record = pool.length > 0 ? pool.pop() : new DebugRecord();
		list.push(record);
		return record;
	}

	static function hook():Void
	{
		if (hooked)
			return;
		hooked = true;
		FlxG.signals.postDraw.add(render);
		FlxG.signals.preStateSwitch.add(unwatchAll);
	}

	static function render():Void
	{
		final gone = [for (camera in layers.keys()) if (!camera.exists || FlxG.cameras.list.indexOf(camera) < 0) camera];
		for (camera in gone)
		{
			layers.get(camera).destroy();
			layers.remove(camera);
		}

		for (camera in FlxG.cameras.list)
		{
			if (camera == null || !camera.exists || FlxG.renderBlit)
				continue;
			final list = records.get(camera);
			var layer = layers.get(camera);
			if (layer == null)
			{
				if (list == null || list.length == 0)
					continue;
				layer = new DebugLayer(camera);
				layers.set(camera, layer);
			}
			layer.begin();
			if (list != null && camera.visible)
				for (record in list)
					layer.draw(record);
			layer.end();
		}
		clearRecords();
	}

	static function clearRecords():Void
	{
		for (list in records)
		{
			for (record in list)
				pool.push(record);
			list.resize(0);
		}
	}
}

private class DebugRecord
{
	public var rect:FlxRect = FlxRect.get();
	public var name:String;
	public var symbol:Bool = false;
	public var pivotX:Float = 0;
	public var pivotY:Float = 0;

	public function new() {}
}

@:access(flixel.FlxCamera)
private class DebugLayer
{
	final sprite:Sprite = new Sprite();
	final labels:Array<TextField> = [];
	final camera:FlxCamera;
	var used:Int = 0;

	public function new(camera:FlxCamera)
	{
		this.camera = camera;
		sprite.mouseEnabled = false;
		sprite.mouseChildren = false;
		camera._scrollRect.addChild(sprite);
	}

	public function begin():Void
	{
		final canvas = camera.canvas;
		if (canvas != null)
		{
			sprite.x = canvas.x;
			sprite.y = canvas.y;
			sprite.scaleX = canvas.scaleX;
			sprite.scaleY = canvas.scaleY;
		}
		if (sprite.parent != null)
			sprite.parent.setChildIndex(sprite, sprite.parent.numChildren - 1);
		sprite.graphics.clear();
		used = 0;
	}

	public function draw(record:DebugRecord):Void
	{
		final gfx = sprite.graphics;
		final scale = 1 / Math.max(0.01, Math.abs(sprite.scaleX));
		final rect = record.rect;
		if (record.symbol)
		{
			if (FlxAnimateDebug.showSymbols)
			{
				gfx.lineStyle(scale, FlxAnimateDebug.symbolColor.rgb, 0.85);
				gfx.drawRect(rect.x, rect.y, rect.width, rect.height);
			}
			if (FlxAnimateDebug.showPivots)
			{
				gfx.lineStyle(scale, 0x000000, 1);
				gfx.beginFill(FlxAnimateDebug.pivotColor.rgb, 1);
				gfx.drawCircle(record.pivotX, record.pivotY, 3 * scale);
				gfx.endFill();
			}
		}
		else
		{
			gfx.lineStyle(scale, FlxAnimateDebug.limbColor.rgb, 0.75);
			gfx.drawRect(rect.x, rect.y, rect.width, rect.height);
		}

		if (FlxAnimateDebug.showNames && record.name != null && (!record.symbol || FlxAnimateDebug.showSymbols))
		{
			final field = nextLabel();
			field.textColor = record.symbol ? FlxAnimateDebug.symbolColor.rgb : FlxAnimateDebug.limbColor.rgb;
			field.text = record.name;
			field.x = rect.x;
			field.y = rect.y;
			field.scaleX = field.scaleY = scale;
		}
	}

	function nextLabel():TextField
	{
		if (used >= labels.length)
		{
			final field = new TextField();
			field.selectable = false;
			field.mouseEnabled = false;
			field.autoSize = LEFT;
			field.background = true;
			field.backgroundColor = 0x000000;
			field.defaultTextFormat = new TextFormat(null, 10, 0xFFFFFF);
			labels.push(field);
			sprite.addChild(field);
		}
		final field = labels[used++];
		field.visible = true;
		return field;
	}

	public function end():Void
	{
		for (i in used...labels.length)
			labels[i].visible = false;
	}

	public function destroy():Void
	{
		if (sprite.parent != null)
			sprite.parent.removeChild(sprite);
		labels.resize(0);
	}
}
