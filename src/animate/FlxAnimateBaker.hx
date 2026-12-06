package animate;

#if !flash
import animate.FlxAnimateController.FlxAnimateAnimation;
import animate.internal.FilterRenderer;
import animate.internal.Frame;
import animate.internal.Timeline;
import flixel.FlxCamera;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxFrame;
import flixel.math.FlxMatrix;
import flixel.math.FlxRect;
import flixel.util.FlxDestroyUtil;
import openfl.display.BitmapData;

class BakedFrame implements IFlxDestroyable
{
	public var frame:FlxFrame;
	public var x:Float;
	public var y:Float;
	public var scale:Float;

	public function new(frame:FlxFrame, x:Float, y:Float, scale:Float)
	{
		this.frame = frame;
		this.x = x;
		this.y = y;
		this.scale = scale;
	}

	public function destroy():Void
	{
		frame = null;
	}
}

class BakedAtlas implements IFlxDestroyable
{
	public var pages(default, null):Array<FlxGraphic> = [];
	public var frames(default, null):Map<Timeline, Map<Int, BakedFrame>> = new Map();
	public var frameCount(default, null):Int = 0;
	public var scale(default, null):Float = 1;
	public var memory(default, null):Float = 0;

	public function new(scale:Float)
	{
		this.scale = scale;
	}

	public function get(timeline:Timeline, index:Int):Null<BakedFrame>
	{
		final list = frames.get(timeline);
		return list != null ? list.get(index) : null;
	}

	@:allow(animate.FlxAnimateBaker)
	function add(timeline:Timeline, index:Int, baked:BakedFrame):Void
	{
		var list = frames.get(timeline);
		if (list == null)
		{
			list = new Map();
			frames.set(timeline, list);
		}
		list.set(index, baked);
		frameCount++;
	}

	@:allow(animate.FlxAnimateBaker)
	function addPage(page:FlxGraphic):Void
	{
		pages.push(page);
		memory += page.width * page.height * 4;
	}

	public function destroy():Void
	{
		for (list in frames)
			for (baked in list)
				baked.destroy();
		frames.clear();
		for (page in pages)
		{
			page.persist = false;
			page.destroyOnNoUse = true;
			if (page.useCount <= 0)
				page.destroy();
		}
		pages = [];
		frameCount = 0;
		memory = 0;
	}
}

typedef BakeRequest =
{
	timeline:Timeline,
	index:Int,
	rect:FlxRect,
	?pageX:Int,
	?pageY:Int,
	?page:Int
}

@:access(animate.FlxAnimate)
@:access(animate.internal.Timeline)
@:access(animate.internal.FilterRenderer)
@:access(openfl.display.Graphics)
@:access(animate.internal.Frame)
@:access(flixel.FlxCamera)
class FlxAnimateBaker
{
	public static var maxPageSize:Int = 2048;
	public static var padding:Int = 2;
	public static var maxFrames:Int = 4096;

	public static function collect(sprite:FlxAnimate, ?animations:Array<String>):Array<{timeline:Timeline, index:Int}>
	{
		final result:Array<{timeline:Timeline, index:Int}> = [];
		final seen:Map<Timeline, Map<Int, Bool>> = new Map();
		final names:Array<String> = animations ?? sprite.anim.getNameList();
		for (name in names)
		{
			final animation = sprite.anim.getByName(name);
			if (animation == null || !(animation is FlxAnimateAnimation))
				continue;
			final timeline:Timeline = cast(animation, FlxAnimateAnimation).timeline;
			if (timeline == null)
				continue;
			var indices = seen.get(timeline);
			if (indices == null)
			{
				indices = new Map();
				seen.set(timeline, indices);
			}
			for (index in animation.frames)
			{
				if (indices.exists(index) || index < 0 || index >= timeline.frameCount)
					continue;
				indices.set(index, true);
				result.push({timeline: timeline, index: index});
			}
		}
		return result;
	}

	public static function bake(sprite:FlxAnimate, ?animations:Array<String>, scale:Float = 1):Null<BakedAtlas>
	{
		if (sprite == null || sprite.library == null || scale <= 0)
			return null;
		final list = collect(sprite, animations);
		if (list.length == 0 || list.length > maxFrames)
			return null;

		final requests:Array<BakeRequest> = [];
		for (entry in list)
		{
			final rect = entry.timeline.getBounds(entry.index, false, null, null, true, true);
			if (rect.width <= 0 || rect.height <= 0)
				rect.set(0, 0, 1, 1);
			requests.push({timeline: entry.timeline, index: entry.index, rect: rect});
		}

		final pageCount = pack(requests, scale);
		if (pageCount < 0)
		{
			for (request in requests)
				request.rect.put();
			return null;
		}

		final atlas = new BakedAtlas(scale);
		final restore:Map<Timeline, Int> = new Map();
		for (request in requests)
			if (!restore.exists(request.timeline))
				restore.set(request.timeline, request.timeline.currentFrame);

		for (page in 0...pageCount)
		{
			final onPage = [for (request in requests) if (request.page == page) request];
			var width:Int = 1;
			var height:Int = 1;
			for (request in onPage)
			{
				width = Std.int(Math.max(width, request.pageX + Math.ceil(request.rect.width * scale) + padding));
				height = Std.int(Math.max(height, request.pageY + Math.ceil(request.rect.height * scale) + padding));
			}
			final bitmap = renderPage(onPage, scale, width, height);
			if (bitmap == null)
			{
				atlas.destroy();
				atlas.frames.clear();
				for (request in requests)
					request.rect.put();
				return null;
			}
			final graphic = FlxGraphic.fromBitmapData(bitmap, false, null, false);
			graphic.persist = true;
			graphic.destroyOnNoUse = false;
			atlas.addPage(graphic);
			for (request in onPage)
			{
				@:privateAccess
				final frame = new FlxFrame(graphic);
				frame.frame = FlxRect.get(request.pageX, request.pageY, Math.ceil(request.rect.width * scale), Math.ceil(request.rect.height * scale));
				frame.sourceSize.set(frame.frame.width, frame.frame.height);
				atlas.add(request.timeline, request.index, new BakedFrame(frame, request.rect.x, request.rect.y, scale));
			}
		}

		for (timeline => frame in restore)
			timeline.currentFrame = frame;
		for (request in requests)
			request.rect.put();
		return atlas;
	}

	static function pack(requests:Array<BakeRequest>, scale:Float):Int
	{
		final sorted = requests.copy();
		sorted.sort((a, b) -> Math.ceil(b.rect.height * scale) - Math.ceil(a.rect.height * scale));
		var page:Int = 0;
		var x:Int = padding;
		var y:Int = padding;
		var shelf:Int = 0;
		for (request in sorted)
		{
			final width = Math.ceil(request.rect.width * scale) + padding;
			final height = Math.ceil(request.rect.height * scale) + padding;
			if (width + padding > maxPageSize || height + padding > maxPageSize)
				return -1;
			if (x + width > maxPageSize)
			{
				x = padding;
				y += shelf;
				shelf = 0;
			}
			if (y + height > maxPageSize)
			{
				page++;
				x = padding;
				y = padding;
				shelf = 0;
			}
			request.page = page;
			request.pageX = x;
			request.pageY = y;
			x += width;
			if (height > shelf)
				shelf = height;
		}
		return page + 1;
	}

	static function renderPage(requests:Array<BakeRequest>, scale:Float, width:Int, height:Int):Null<BitmapData>
	{
		return FilterRenderer.renderToBitmap((camera:FlxCamera, matrix:FlxMatrix) ->
		{
			Frame.__isDirtyCall = false;
			camera.width = width;
			camera.height = height;
			final local = new FlxMatrix();
			for (request in requests)
			{
				local.identity();
				local.translate(-request.rect.x, -request.rect.y);
				local.scale(scale, scale);
				local.translate(request.pageX, request.pageY);
				request.timeline.currentFrame = request.index;
				request.timeline.draw(camera, local);
			}
			camera.render();
			if (camera.canvas.graphics.__bounds != null)
				camera.canvas.graphics.__bounds.setTo(0, 0, width, height);
		});
	}
}
#end
