package animate.internal;

import animate.FlxAnimateJson;
import animate.internal.elements.Element;
import animate.internal.elements.SymbolInstance;
import flixel.FlxCamera;
import flixel.math.FlxMath;
import flixel.math.FlxMatrix;
import flixel.math.FlxPoint;
import flixel.math.FlxRect;
import flixel.util.FlxDestroyUtil;
import openfl.geom.ColorTransform;

using flixel.util.FlxColorTransformUtil;

/**
 * Moves the elements of a keyframe towards the ones of the next keyframe of its layer, like the classic tweens of Adobe Animate.
 * Position, scale, rotation, skew and color are interpolated around the transformation point of each symbol.
 */
@:access(animate.internal.Frame)
@:access(animate.internal.elements.AnimateElement)
class Tween implements IFlxDestroyable
{
	/**
	 * If the tween moves on every game frame, instead of only when the animation changes its frame.
	 */
	public var applyInterpolation(default, set):Bool = false;

	/**
	 * The kind of tween, only ``MOTION`` is interpolated.
	 */
	public var tweenType:TweenType = MOTION;

	/**
	 * How strong the ease is, from -100 (starts slow) to 100 (ends slow).
	 */
	public var ease:Float = 0;

	/**
	 * Custom ease, a list of cubic curves from (0, 0) to (1, 1). Used instead of ``ease`` when it has at least 4 points.
	 */
	public var curve:Null<Array<FlxPoint>>;

	/**
	 * Function to use instead of ``ease`` and ``curve``, such as the ones from ``FlxEase``.
	 */
	public var easeFunction:Null<Float->Float>;

	/**
	 * Which way the elements turn. ``AUTO`` goes the shortest way and ``NONE`` keeps the starting angle.
	 */
	public var rotate:TweenRotate = AUTO;

	/**
	 * Complete turns to add, only for ``CLOCKWISE`` and ``COUNTER_CLOCKWISE``.
	 */
	public var rotateTimes:Int = 0;

	/**
	 * If the size of the elements is also interpolated.
	 */
	public var scale:Bool = true;

	public var snap:Bool = true;
	public var sync:Bool = true;

	@:allow(animate)
	static var frameFraction:Float = 0;

	@:allow(animate)
	static var usesFraction:Bool = false;

	var keyframe:Null<Frame>;

	var _partners:Null<Array<Int>>;
	var _elementCount:Int = -1;
	var _partnerCount:Int = -1;

	final _pose:FlxMatrix = new FlxMatrix();
	final _placed:FlxMatrix = new FlxMatrix();
	final _transform:ColorTransform = new ColorTransform();
	final _from:TweenPose = new TweenPose();
	final _to:TweenPose = new TweenPose();

	public function new(keyframe:Frame, ?tween:TweenJson)
	{
		this.keyframe = keyframe;

		@:privateAccess {
			var parent = keyframe.layer != null && keyframe.layer.timeline != null ? keyframe.layer.timeline.parent : null;
			if (parent != null && parent._settings != null)
				applyInterpolation = parent._settings.applyInterpolation ?? false;
		}

		if (tween == null)
			return;

		tweenType = switch (tween.TP)
		{
			case "MT" | "motion": MOTION;
			case "MTO" | "motion_OBJECT": MOTION_OBJECT;
			default: NONE;
		}

		final points = tween.CV;
		if (points != null)
			curve = [for (point in points) FlxPoint.get(point.x, point.y)];

		ease = tween.ES ?? 0;
		rotate = tween.RT ?? AUTO;
		rotateTimes = tween.RTT ?? 0;
		scale = tween.SL ?? true;
		snap = tween.SP ?? true;
		sync = tween.SC ?? true;
	}

	function set_applyInterpolation(value:Bool):Bool
	{
		if (value)
			usesFraction = true;
		return applyInterpolation = value;
	}

	/**
	 * If something moves in this keyframe because of the tween.
	 */
	public function isActive():Bool
	{
		final next = nextKeyframe();
		if (next == null)
			return false;

		for (i in 0...keyframe.elements.length)
		{
			if (partnerOf(i, next) != null)
				return true;
		}

		return false;
	}

	/**
	 * How much of the way to the next keyframe is done, with the ease applied.
	 *
	 * @param frameIndex	Frame relative to the start of the keyframe, it can be between two frames.
	 */
	public function getProgress(frameIndex:Float):Float
	{
		if (keyframe == null || keyframe.duration <= 0)
			return 0;

		final time = FlxMath.bound(frameIndex / keyframe.duration, 0, 1);

		if (easeFunction != null)
			return easeFunction(time);

		if (curve != null && curve.length >= 4)
			return curveAt(time);

		return time + (ease / 100) * time * (1 - time);
	}

	function curveAt(time:Float):Float
	{
		var start = 0;
		while (start + 6 < curve.length && time > curve[start + 3].x)
			start += 3;

		final p0 = curve[start];
		final p1 = curve[start + 1];
		final p2 = curve[start + 2];
		final p3 = curve[start + 3];

		if (time <= p0.x)
			return p0.y;
		if (time >= p3.x)
			return p3.y;

		var low = 0.0;
		var high = 1.0;
		for (_ in 0...24)
		{
			final middle = (low + high) / 2;
			if (cubic(p0.x, p1.x, p2.x, p3.x, middle) < time)
				low = middle;
			else
				high = middle;
		}

		return cubic(p0.y, p1.y, p2.y, p3.y, (low + high) / 2);
	}

	static inline function cubic(a:Float, b:Float, c:Float, d:Float, t:Float):Float
	{
		final rest = 1 - t;
		return rest * rest * rest * a + 3 * rest * rest * t * b + 3 * rest * t * t * c + t * t * t * d;
	}

	function nextKeyframe():Null<Frame>
	{
		if (tweenType != MOTION || keyframe == null || keyframe.layer == null)
			return null;

		final next = keyframe.layer.getFrameAtIndex(keyframe.index + keyframe.duration);
		return next == null || next == keyframe || next.elements.length <= 0 ? null : next;
	}

	function partnerOf(index:Int, next:Frame):Null<Element>
	{
		if (_partners == null || _elementCount != keyframe.elements.length || _partnerCount != next.elements.length)
			matchElements(next);

		final partner = _partners[index];
		return partner < 0 ? null : next.elements[partner];
	}

	function matchElements(next:Frame):Void
	{
		final elements = keyframe.elements;
		final others = next.elements;
		final used:Array<Bool> = [for (_ in others) false];

		_elementCount = elements.length;
		_partnerCount = others.length;
		_partners = [for (_ in elements) -1];

		for (i in 0...elements.length)
		{
			if (i < others.length && isSame(elements[i], others[i]))
			{
				_partners[i] = i;
				used[i] = true;
			}
		}

		for (i in 0...elements.length)
		{
			if (_partners[i] >= 0)
				continue;

			for (j in 0...others.length)
			{
				if (!used[j] && isSame(elements[i], others[j]))
				{
					_partners[i] = j;
					used[j] = true;
					break;
				}
			}
		}

		if (elements.length != others.length)
			return;

		for (i in 0...elements.length)
		{
			if (_partners[i] < 0 && !used[i])
			{
				_partners[i] = i;
				used[i] = true;
			}
		}
	}

	static function isSame(first:Element, second:Element):Bool
	{
		if ((first is SymbolInstance) && (second is SymbolInstance))
			return first.toSymbolInstance().symbolName == second.toSymbolInstance().symbolName;

		if (first.elementType != ATLAS || second.elementType != ATLAS)
			return false;

		final frame = first.toAtlasInstance().frame;
		final other = second.toAtlasInstance().frame;
		return frame != null && other != null && frame.name == other.name;
	}

	public function drawTransform(camera:FlxCamera, currentFrame:Int, parentMatrix:FlxMatrix, ?command:AnimateDrawCommand):Void
	{
		final next = nextKeyframe();
		final relative = currentFrame - keyframe.index;
		final amount = next == null ? 0.0 : getProgress(relative + (applyInterpolation ? frameFraction : 0));

		if (next == null || (amount == 0 && relative == 0))
		{
			keyframe._drawElements(camera, currentFrame, parentMatrix, command);
			return;
		}

		for (i in 0...keyframe.elements.length)
		{
			final element = keyframe.elements[i];
			if (!element.visible)
				continue;

			final partner = partnerOf(i, next);
			if (partner == null)
			{
				element.draw(camera, currentFrame, keyframe.index, parentMatrix, command);
				continue;
			}

			final colored = element.isColored || partner.isColored;
			final transform = element.transform;
			final wasColored = element.isColored;
			if (colored)
			{
				mixColors(element, partner, amount);
				element._transform ??= new ColorTransform();
				element.transform = _transform;
				element.isColored = true;
			}

			final own = element.matrix;
			if (place(element, partner, amount, parentMatrix))
			{
				element.draw(camera, currentFrame, keyframe.index, _placed, command);
			}
			else
			{
				element.matrix = _pose;
				element.draw(camera, currentFrame, keyframe.index, parentMatrix, command);
				element.matrix = own;
			}

			if (colored)
			{
				element.transform = transform;
				element.isColored = wasColored;
			}
		}
	}

	@:allow(animate.internal.Frame)
	function getElementBounds(index:Int, frameIndex:Int, ?rect:FlxRect, ?matrix:FlxMatrix, includeFilters:Bool, useCachedBounds:Bool):FlxRect
	{
		final element = keyframe.elements[index];
		final next = nextKeyframe();
		final partner = next == null ? null : partnerOf(index, next);
		if (partner == null)
			return element.getBounds(frameIndex, rect, matrix, includeFilters, useCachedBounds);

		if (place(element, partner, getProgress(frameIndex), matrix))
			return element.getBounds(frameIndex, rect, _placed, includeFilters, useCachedBounds);

		final own = element.matrix;
		element.matrix = _pose;
		final result = element.getBounds(frameIndex, rect, matrix, includeFilters, useCachedBounds);
		element.matrix = own;
		return result;
	}

	function place(element:Element, partner:Element, amount:Float, parentMatrix:Null<FlxMatrix>):Bool
	{
		mixMatrices(element, partner, amount);

		final own = element.matrix;
		if (Math.abs(own.a * own.d - own.b * own.c) < 0.000001)
			return false;

		_placed.copyFrom(own);
		_placed.invert();
		_placed.concat(_pose);
		if (parentMatrix != null)
			_placed.concat(parentMatrix);
		return true;
	}

	function mixMatrices(element:Element, partner:Element, amount:Float):Void
	{
		final start = element.matrix;
		final end = partner.matrix;

		var pivotX = 0.0;
		var pivotY = 0.0;
		var endPivotX = 0.0;
		var endPivotY = 0.0;
		if ((element is SymbolInstance) && (partner is SymbolInstance))
		{
			final pivot = element.toSymbolInstance().transformationPoint;
			final endPivot = partner.toSymbolInstance().transformationPoint;
			pivotX = pivot.x;
			pivotY = pivot.y;
			endPivotX = endPivot.x;
			endPivotY = endPivot.y;
		}

		_from.set(start);
		_to.set(end);

		var turnX = _to.skewX - _from.skewX;
		var turnY = _to.skewY - _from.skewY;
		switch (rotate)
		{
			case NONE:
				turnX = 0;
				turnY = 0;
			case CLOCKWISE | COUNTER_CLOCKWISE:
				final way = rotate == CLOCKWISE ? 1 : -1;
				final difference = shortest(turnX - turnY);
				turnY = shortest(turnY);
				if (Math.abs(turnY) < 0.0001)
					turnY = 0;
				else if (turnY * way < 0)
					turnY += way * Math.PI * 2;
				turnY += way * rotateTimes * Math.PI * 2;
				turnX = turnY + difference;
			default:
				turnX = shortest(turnX);
				turnY = shortest(turnY);
		}

		final scaleX = scale ? FlxMath.lerp(_from.scaleX, _to.scaleX, amount) : _from.scaleX;
		final scaleY = scale ? FlxMath.lerp(_from.scaleY, _to.scaleY, amount) : _from.scaleY;
		final skewX = _from.skewX + turnX * amount;
		final skewY = _from.skewY + turnY * amount;

		final a = Math.cos(skewY) * scaleX;
		final b = Math.sin(skewY) * scaleX;
		final c = -Math.sin(skewX) * scaleY;
		final d = Math.cos(skewX) * scaleY;

		final localX = FlxMath.lerp(pivotX, endPivotX, amount);
		final localY = FlxMath.lerp(pivotY, endPivotY, amount);
		final worldX = FlxMath.lerp(start.transformX(pivotX, pivotY), end.transformX(endPivotX, endPivotY), amount);
		final worldY = FlxMath.lerp(start.transformY(pivotX, pivotY), end.transformY(endPivotX, endPivotY), amount);

		_pose.setTo(a, b, c, d, worldX - (localX * a + localY * c), worldY - (localX * b + localY * d));
	}

	static function shortest(angle:Float):Float
	{
		final turn = Math.PI * 2;
		return angle - turn * Math.round(angle / turn);
	}

	function mixColors(element:Element, partner:Element, amount:Float):Void
	{
		final from = element.isColored ? element.transform : null;
		final to = partner.isColored ? partner.transform : null;

		_transform.redMultiplier = FlxMath.lerp(from?.redMultiplier ?? 1.0, to?.redMultiplier ?? 1.0, amount);
		_transform.greenMultiplier = FlxMath.lerp(from?.greenMultiplier ?? 1.0, to?.greenMultiplier ?? 1.0, amount);
		_transform.blueMultiplier = FlxMath.lerp(from?.blueMultiplier ?? 1.0, to?.blueMultiplier ?? 1.0, amount);
		_transform.alphaMultiplier = FlxMath.lerp(from?.alphaMultiplier ?? 1.0, to?.alphaMultiplier ?? 1.0, amount);

		_transform.redOffset = FlxMath.lerp(from?.redOffset ?? 0.0, to?.redOffset ?? 0.0, amount);
		_transform.greenOffset = FlxMath.lerp(from?.greenOffset ?? 0.0, to?.greenOffset ?? 0.0, amount);
		_transform.blueOffset = FlxMath.lerp(from?.blueOffset ?? 0.0, to?.blueOffset ?? 0.0, amount);
		_transform.alphaOffset = FlxMath.lerp(from?.alphaOffset ?? 0.0, to?.alphaOffset ?? 0.0, amount);
	}

	public function destroy():Void
	{
		keyframe = null;
		easeFunction = null;
		_partners = null;
		curve = FlxDestroyUtil.putArray(curve);
	}
}

private class TweenPose
{
	public var scaleX:Float = 1;
	public var scaleY:Float = 1;
	public var skewX:Float = 0;
	public var skewY:Float = 0;

	public function new() {}

	public function set(matrix:FlxMatrix):Void
	{
		scaleX = Math.sqrt(matrix.a * matrix.a + matrix.b * matrix.b);
		scaleY = Math.sqrt(matrix.c * matrix.c + matrix.d * matrix.d);

		if (matrix.a * matrix.d - matrix.b * matrix.c < 0)
			scaleX = -scaleX;

		final hasX = scaleX != 0;
		final hasY = scaleY != 0;
		skewY = hasX ? Math.atan2(scaleX < 0 ? -matrix.b : matrix.b, scaleX < 0 ? -matrix.a : matrix.a) : 0;
		skewX = hasY ? Math.atan2(-matrix.c, matrix.d) : skewY;
		if (!hasX)
			skewY = skewX;
	}
}

enum abstract TweenRotate(String) from String
{
	var NONE = "none";
	var AUTO = "auto";
	var CLOCKWISE = "clockwise";
	var COUNTER_CLOCKWISE = "counter-clockwise";
}

enum abstract TweenType(String)
{
	var NONE = "N";
	var MOTION = "MT";
	var MOTION_OBJECT = "MTO";
}
