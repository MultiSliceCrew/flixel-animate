package animate.internal.elements;

import animate.FlxAnimateJson;
import animate.internal.elements.Element;
import flixel.FlxCamera;
import flixel.math.FlxMath;
import flixel.math.FlxMatrix;
import flixel.math.FlxPoint;
import flixel.math.FlxRect;
import flixel.util.FlxColor;
import flixel.util.FlxDestroyUtil;
import flixel.util.typeLimit.OneOfTwo;
import openfl.geom.ColorTransform;

using flixel.util.FlxColorTransformUtil;

class SymbolInstance extends AnimateElement<SymbolInstanceJson>
{
	public var libraryItem:SymbolItem;
	public var firstFrame:Int = 0;
	public var lastFrame:Int = -1;
	public var loopType:LoopType = LOOP;
	public var symbolName(get, never):String;
	public var transformationPoint:FlxPoint;

	public function new(?data:SymbolInstanceJson, ?parent:FlxAnimateFrames, ?frame:Frame)
	{
		_drawCommand = new AnimateDrawCommand();

		super(data, parent, frame);
		this.elementType = GRAPHIC;

		this.transformationPoint = FlxPoint.get();

		if (data == null)
			return;

		this.libraryItem = parent.getSymbol(data.SN, data.BM);
		this.matrix = data.MX.toMatrix(this.matrix);
		this.firstFrame = data.FF;
		this.lastFrame = data.LF;
		this.isColored = false;

		this.loopType = switch (data.LP)
		{
			case "PO" | "playonce" | "play once": LoopType.PLAY_ONCE;
			case "SF" | "singleframe" | "single frame": LoopType.SINGLE_FRAME;
			case "LR" | "RL" | "loopreverse" | "loop reverse" | "reverseloop": LoopType.LOOP_REVERSE;
			case "POR" | "RPO" | "playoncereverse" | "play once reverse" | "reverseplayonce": LoopType.PLAY_ONCE_REVERSE;
			default: LoopType.LOOP;
		}

		var trp:Null<PointJson> = data.TRP;
		if (trp != null)
			this.transformationPoint.set(trp.x, trp.y);
		else
			this.transformationPoint.set(0.0, 0.0);

		if (libraryItem == null)
			libraryItem = parent.getMissingSymbol(data.SN);

		var color = data.C;
		if (color != null)
		{
			switch (color.M)
			{
				case "AD" | "Advanced":
					setColorTransform(color.RM, color.GM, color.BM, color.AM, color.RO, color.GO, color.BO, color.AO);
				case "CA" | "Alpha":
					setColorTransform(1.0, 1.0, 1.0, color.AM, 0.0, 0.0, 0.0, 0.0);
				case "CBRT" | "Brightness":
					var brightness = color.BRT;
					var colorMult = 1.0 - Math.abs(brightness);
					var colorOff = brightness >= 0.0 ? brightness * 255.0 : 0.0;
					setColorTransform(colorMult, colorMult, colorMult, 1.0, colorOff, colorOff, colorOff, 0.0);
				case "T" | "Tint":
					var tint:FlxColor = FlxColor.fromString(color.TC);
					var tintMult:Float = color.TM;
					var mult:Float = 1.0 - tintMult;
					setColorTransform(mult, mult, mult, 1.0, tint.red * tintMult, tint.green * tintMult, tint.blue * tintMult, 0.0);
			}
		}
	}

	/**
	 * Swaps the attached ``SymbolItem`` to a different one from the library or added by the user.
	 * @param newItem	New ``SymbolItem`` name or object to replace the current symbol with.
	 */
	public function swapSymbol(newItem:OneOfTwo<String, SymbolItem>):Void
	{
		if (newItem is String)
		{
			if (libraryItem != null)
			{
				var foundItem = libraryItem.timeline.parent.getSymbol(newItem);
				if (foundItem != null)
					libraryItem = foundItem;
			}
		}
		else
		{
			libraryItem = newItem;
		}
	}

	/**
	 * Returns the timeline frame index needed to be rendered at a specific frame, while taking loop types into consideration.
	 * @param index 		Index of the timeline to render.
	 * @param frameIndex 	Optional, relative frame index of the current keyframe the symbol instance is stored at.
	 * @return				Found frame index for rendering at a specific frame.
	 */
	public function getFrameIndex(index:Int, frameIndex:Int = 0):Int
	{
		frameIndex = firstFrame + (index - frameIndex);

		final lastIndex:Int = libraryItem.timeline.frameCount - 1;
		if (lastIndex < 0)
			return 0;

		final hasLastFrame:Bool = (lastFrame > -1);
		final doWrap:Bool = hasLastFrame && (lastFrame < firstFrame);

		final length:Int = (doWrap ? lastIndex : (hasLastFrame ? FlxMath.minInt(lastFrame, lastIndex) : lastIndex)) - firstFrame + 1;
		final totalLength:Int = doWrap ? length + (lastFrame + 1) : length;

		switch (loopType)
		{
			case LoopType.LOOP_REVERSE | LoopType.PLAY_ONCE_REVERSE:
				final high:Int = hasLastFrame ? FlxMath.minInt(FlxMath.maxInt(firstFrame, lastFrame), lastIndex) : lastIndex;
				final low:Int = hasLastFrame ? FlxMath.minInt(firstFrame, lastFrame) : 0;
				final backwards:Int = firstFrame - (frameIndex - firstFrame);
				if (loopType == LoopType.PLAY_ONCE_REVERSE)
					return backwards < low ? low : (backwards > high ? high : backwards);
				return FlxMath.wrap(backwards, low, high);

			case LoopType.LOOP:
				if (doWrap)
				{
					frameIndex = ((frameIndex - firstFrame) % totalLength + totalLength) % totalLength;
				}
				else
				{
					if (hasLastFrame)
						return FlxMath.wrap(frameIndex, firstFrame, FlxMath.minInt(lastFrame, lastIndex));

					return FlxMath.wrap(frameIndex, 0, lastIndex);
				}

			case LoopType.PLAY_ONCE:
				frameIndex = FlxMath.minInt((frameIndex - firstFrame), totalLength - 1);

			case LoopType.SINGLE_FRAME:
				return firstFrame;
		}

		if (frameIndex < length)
			return firstFrame + frameIndex;

		if (doWrap)
			return (frameIndex - length);

		return -1 + (frameIndex - length);
	}

	/**
	 * Method used internally to check if a symbol has simple rendering (one frame).
	 * @return If the symbol has simple rendering or not.
	 */
	public function isSimpleSymbol():Bool
	{
		var timeline = libraryItem.timeline;

		if (timeline.frameCount == 1)
			return true;

		if (loopType == SINGLE_FRAME)
			return true;

		// TODO: more indepth check through layers

		return false;
	}

	var _tmpMatrix:FlxMatrix = new FlxMatrix();

	override function getBounds(frameIndex:Int, ?rect:FlxRect, ?matrix:FlxMatrix, includeFilters:Bool = true, useCachedBounds:Bool = false):FlxRect
	{
		// TODO: look into this
		// Patch-on fix for a really weird fucking bug
		final name = symbolName;
		if (libraryItem != null && libraryItem.timeline.parent.existsSymbol(name))
			libraryItem = libraryItem.timeline.parent.getSymbol(name);

		// Prepare the bounds matrix
		var targetMatrix:FlxMatrix;
		if (matrix != null)
		{
			_tmpMatrix.copyFrom(this.matrix);
			_tmpMatrix.concat(matrix);
			targetMatrix = _tmpMatrix;
		}
		else
		{
			targetMatrix = this.matrix;
		}

		// Get the bounds of the symbol item timeline
		return libraryItem.timeline.getBounds(getFrameIndex(frameIndex, 0), null, rect, targetMatrix, includeFilters, useCachedBounds);
	}

	var _drawCommand:AnimateDrawCommand;
	var _tintTransform:ColorTransform = new ColorTransform();

	override function draw(camera:FlxCamera, index:Int, frameIndex:Int, parentMatrix:FlxMatrix, ?command:AnimateDrawCommand):Void
	{
		if (command != null)
		{
			_drawCommand.copyFrom(command);
			command = _drawCommand;

			libraryItem.timeline.currentFrame = getFrameIndex(index, frameIndex);

			if (command.onSymbolDraw != null)
				command.onSymbolDraw(this, command);
		}

		drawCommand.prepareCommand(command, this);

		if (!drawCommand.isVisible())
			return;

		final owner:Null<FlxAnimate> = command != null ? command.parentSprite : null;
		if (owner != null && owner.hasSymbolTracking && libraryItem != null)
			owner.recordSymbol(libraryItem.name, this, parentMatrix, camera);
		if (owner != null && owner.hasSymbolOverrides && libraryItem != null)
		{
			final name:String = libraryItem.name;
			if (owner.hiddenSymbols.exists(name))
				return;

			final tint:Null<ColorTransform> = owner.symbolColors.get(name);
			if (tint != null)
			{
				if (drawCommand.transform != null)
					_tintTransform.setMultipliers(drawCommand.transform.redMultiplier, drawCommand.transform.greenMultiplier, drawCommand.transform.blueMultiplier,
						drawCommand.transform.alphaMultiplier);
				else
					_tintTransform.setMultipliers(1, 1, 1, 1);
				if (drawCommand.transform != null)
					_tintTransform.setOffsets(drawCommand.transform.redOffset, drawCommand.transform.greenOffset, drawCommand.transform.blueOffset,
						drawCommand.transform.alphaOffset);
				else
					_tintTransform.setOffsets(0, 0, 0, 0);
				_tintTransform.concat(tint);
				drawCommand.transform = _tintTransform;
			}

			final swap:Null<String> = owner.symbolSwaps.get(name);
			if (swap != null && owner.library != null && owner.library.existsSymbol(swap))
			{
				final original:SymbolItem = libraryItem;
				libraryItem = owner.library.getSymbol(swap);
				_drawTimeline(camera, index, frameIndex, parentMatrix, drawCommand);
				libraryItem = original;
				return;
			}
		}

		_drawTimeline(camera, index, frameIndex, parentMatrix, drawCommand);

		#if FLX_DEBUG
		if (FlxAnimate.drawDebugPivot)
			_drawPivot(camera, parentMatrix);
		#end
	}

	function _drawTimeline(camera:FlxCamera, index:Int, frameIndex:Int, parentMatrix:FlxMatrix, ?command:AnimateDrawCommand):Void
	{
		_mat.copyFrom(matrix);
		_mat.concat(parentMatrix);
		final owner:Null<FlxAnimate> = command != null ? command.parentSprite : null;
		final forced:Null<Int> = owner != null && owner.hasSymbolFrames ? owner.symbolFrames.get(libraryItem.name) : null;
		if (forced != null)
			libraryItem.timeline.currentFrame = forced < 0 ? 0 : (forced >= libraryItem.timeline.frameCount ? libraryItem.timeline.frameCount - 1 : forced);
		else
			libraryItem.timeline.currentFrame = getFrameIndex(index, frameIndex);

		if (owner != null && (owner.cullSymbols || FlxAnimateDebug.isWatching(owner)) && !Frame.__isDirtyCall)
		{
			final timeline = libraryItem.timeline;
			final bounds = timeline.getBounds(timeline.currentFrame, false, _cullRect, _mat, false, true);
			if (!bounds.isEmpty)
			{
				if (owner.cullSymbols && !overlapsView(camera, bounds))
				{
					owner.culledSymbols++;
					return;
				}
				if (FlxAnimateDebug.isWatching(owner))
					FlxAnimateDebug.recordSymbol(camera, bounds, libraryItem.name, _mat.transformX(transformationPoint.x, transformationPoint.y),
						_mat.transformY(transformationPoint.x, transformationPoint.y));
			}
		}

		final fraction:Float = Tween.frameFraction;
		if (fraction != 0 && (forced != null || getFrameIndex(index + 1, frameIndex) == libraryItem.timeline.currentFrame))
		{
			Tween.frameFraction = 0;
			libraryItem.timeline.draw(camera, _mat, command);
			Tween.frameFraction = fraction;
			return;
		}

		libraryItem.timeline.draw(camera, _mat, command);
	}

	static final _cullRect:FlxRect = FlxRect.get();

	static inline function overlapsView(camera:FlxCamera, bounds:FlxRect):Bool
	{
		return bounds.right > camera.viewMarginLeft && bounds.x < camera.viewMarginRight && bounds.bottom > camera.viewMarginTop
			&& bounds.y < camera.viewMarginBottom;
	}

	#if FLX_DEBUG
	function _drawPivot(camera:FlxCamera, parentMatrix:FlxMatrix):Void
	{
		var parentX:Float = matrix.transformX(transformationPoint.x, transformationPoint.y);
		var parentY:Float = matrix.transformY(transformationPoint.x, transformationPoint.y);

		var pivotX = parentMatrix.transformX(parentX, parentY);
		var pivotY = parentMatrix.transformY(parentX, parentY);

		final view:FlxRect = #if (flixel >= "5.2.0") camera.getViewMarginRect() #else FlxRect.get(camera.viewOffsetX, camera.viewOffsetY,
			camera.viewOffsetWidth, camera.viewOffsetHeight) #end;

		if ((pivotX + 5) > view.x && pivotX < view.right && (pivotY + 5) > view.y && pivotY < view.bottom)
		{
			#if flash
			flixel.FlxG.signals.postDraw.addOnce(() ->
			{
				@:privateAccess final point = camera.transformPoint(FlxPoint.get(pivotX, pivotY));
				AtlasInstance._fillRect.setTo(point.x - 3.5, point.y - 3.5, 7, 7);
				camera.buffer.fillRect(AtlasInstance._fillRect, 0xff000000);
				AtlasInstance._fillRect.setTo(point.x - 2.5, point.y - 2.5, 5, 5);
				camera.buffer.fillRect(AtlasInstance._fillRect, 0xffffffff);
				point.put();
			});
			#else
			final gfx = camera.debugLayer.graphics;
			gfx.lineStyle(1 / camera.zoom, 0xff000000);
			gfx.beginFill(0xffffffff);
			gfx.drawCircle(pivotX, pivotY, 5 / camera.zoom);
			gfx.endFill();
			#end
		}

		view.put();
	}
	#end

	inline function get_symbolName():String
	{
		return libraryItem != null ? libraryItem.name : "";
	}

	@:allow(animate.internal.elements.Element)
	@:allow(animate.FlxAnimateFrames)
	private static function _fromJson(si:SymbolInstanceJson, ?parent:FlxAnimateFrames, ?frame:Frame):SymbolInstance
	{
		return switch (si.ST)
		{
			case "B" | "button":
				new ButtonInstance(si, parent, frame);
			case "MC" | "movieclip":
				new MovieClipInstance(si, parent, frame);
			default:
				new SymbolInstance(si, parent, frame);
		};
	}

	override function destroy()
	{
		super.destroy();
		transformationPoint = FlxDestroyUtil.put(transformationPoint);
		libraryItem = null;
		_tmpMatrix = null;
		_drawCommand = null;
	}

	public function toString():String
	{
		return '{name: ${libraryItem?.name}, matrix: $matrix}';
	}
}

enum abstract LoopType(Int) to Int
{
	var LOOP;
	var PLAY_ONCE;
	var SINGLE_FRAME;
	var LOOP_REVERSE;
	var PLAY_ONCE_REVERSE;

	public function toString():String
	{
		return switch (cast this : LoopType)
		{
			case LOOP: "loop";
			case PLAY_ONCE: "play_once";
			case SINGLE_FRAME: "single_frame";
			case LOOP_REVERSE: "loop_reverse";
			case PLAY_ONCE_REVERSE: "play_once_reverse";
		}
	}
}
