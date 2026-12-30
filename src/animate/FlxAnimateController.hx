package animate;

import animate.internal.Timeline;
import animate.internal.elements.Element;
import flixel.FlxG;
import flixel.animation.FlxAnimation;
import flixel.animation.FlxAnimationController;
import flixel.graphics.frames.FlxFrame;
import flixel.math.FlxMath;
import flixel.math.FlxRect;
import flixel.util.FlxDestroyUtil;
import flixel.util.FlxSignal.FlxTypedSignal;

using StringTools;

@:access(animate.FlxAnimate)
class FlxAnimateController extends FlxAnimationController
{
	/**
	 * Dispatches each time the current animation's frame label changes.
	 * Exclusive to Texture Atlas animations.
	 *
	 * @param frameLabel The label of the current frame
	 */
	public final onFrameLabel = new FlxTypedSignal<(frameLabel:String) -> Void>();

	final labelEvents:Map<String, Array<Void->Void>> = [];

	/**
	 * When above `0`, every `play` that changes animation crossfades for this many seconds.
	 * Only used for Texture Atlas animations.
	 */
	public var autoCrossfade:Float = 0;

	final animSpeeds:Map<String, Float> = [];
	var pendingBlend:Float = 0;

	public function new(sprite:FlxAnimate)
	{
		super(sprite);
		onFrameLabel.add(dispatchLabelEvents);
	}

	/**
	 * How much of the time of the current frame has passed, negative when the animation goes backwards.
	 * It's always 0 when the animation is stopped or when the next frame isn't the one beside the current one.
	 */
	public var frameFraction(get, never):Float;

	@:access(flixel.animation.FlxAnimation)
	function get_frameFraction():Float
	{
		final current = _curAnim;
		if (current == null || current.finished || current.paused || current.frames == null)
			return 0;

		final step = current.reversed ? -1 : 1;
		final position = current.curFrame;
		final next = position + step;
		if (next < 0 || next >= current.frames.length || current.frames[next] - current.frames[position] != step)
			return 0;

		final length = #if (flixel >= "5.3.0") current.getCurrentFrameDuration() #else current.delay #end;
		return length <= 0 ? 0 : step * FlxMath.bound(current._frameTimer / length, 0, 1);
	}

	/**
	 * Plays an animation while the old one fades out on top for `duration` seconds,
	 * so poses change smoothly instead of popping. Only Texture Atlas animations blend.
	 */
	public function crossfade(animName:String, duration:Float = 0.15, force:Bool = false, reversed:Bool = false, frame:Int = 0):Void
	{
		pendingBlend = duration;
		play(animName, force, reversed, frame);
		pendingBlend = 0;
	}

	/**
	 * Sets how fast an animation plays every time it starts, `1` is normal speed.
	 */
	public function setSpeed(animName:String, speed:Float):Void
	{
		animSpeeds.set(animName, speed);
		if (curAnim != null && curAnim.name == animName)
			curAnim.timeScale = speed;
	}

	/**
	 * The speed set with `setSpeed`, `1` when none was set.
	 */
	public function getSpeed(animName:String):Float
	{
		final speed = animSpeeds.get(animName);
		return speed != null ? speed : 1;
	}

	/**
	 * Calls a function every time playback reaches a keyframe with this frame label.
	 * Handy for sounds or effects marked inside Adobe Animate.
	 */
	public function addLabelEvent(label:String, event:Void->Void):Void
	{
		if (label == null || event == null)
			return;
		var list = labelEvents.get(label);
		if (list == null)
		{
			list = [];
			labelEvents.set(label, list);
		}
		list.push(event);
	}

	public function removeLabelEvents(?label:String, ?event:Void->Void):Void
	{
		if (label == null)
		{
			labelEvents.clear();
			return;
		}
		if (event == null)
		{
			labelEvents.remove(label);
			return;
		}
		final list = labelEvents.get(label);
		if (list != null)
			list.remove(event);
	}

	public function hasLabelEvents(label:String):Bool
	{
		return labelEvents.exists(label) && labelEvents.get(label).length > 0;
	}

	function dispatchLabelEvents(label:String):Void
	{
		final list = labelEvents.get(label);
		if (list == null)
			return;
		for (event in list.copy())
			event();
	}

	/**
	 * Plays frame labels one after another, adding an animation for each label that is not one yet.
	 * The last one loops when ``loopLast`` is true, like an intro followed by an idle.
	 *
	 * @return The labels that were found and queued.
	 */
	public function playLabels(labels:Array<String>, loopLast:Bool = true, ?frameRate:Float, force:Bool = true):Array<String>
	{
		final found:Array<String> = [];
		for (i in 0...labels.length)
		{
			final label = labels[i];
			final looped = loopLast && i == labels.length - 1;
			if (!exists(label) && !addByFrameLabelIfFound(label, label, frameRate, looped))
				continue;
			final anim = getByName(label);
			if (anim != null)
				anim.looped = looped;
			found.push(label);
		}
		if (found.length == 0)
			return found;
		clearQueue();
		play(found[0], force);
		for (i in 1...found.length)
			queue(found[i]);
		return found;
	}

	/**
	 * Plays one of the given animations at random, skipping names that do not exist.
	 * @return The name that was played, or null when none of them exist.
	 */
	public function playRandom(names:Array<String>, force:Bool = true, avoidCurrent:Bool = true):Null<String>
	{
		final available = [for (name in names) if (exists(name)) name];
		if (available.length == 0)
			return null;
		if (avoidCurrent && available.length > 1 && name != null)
			available.remove(name);
		final picked = available[FlxG.random.int(0, available.length - 1)];
		play(picked, force);
		return picked;
	}

	/**
	 * How far the current animation is inside the frame label it is on, from 0 to 1.
	 * Returns -1 when the current frame has no label.
	 */
	public var labelProgress(get, never):Float;

	function get_labelProgress():Float
	{
		if (!isAnimate || _curAnim == null)
			return -1;
		final curAnim:FlxAnimateAnimation = cast _curAnim;
		final label = currentFrameLabel;
		if (label == null || label.length == 0)
			return -1;
		final range = curAnim.timeline?.getFrameLabelRange(label);
		if (range == null)
			return -1;
		final frame = curAnim.frames[_curAnim.curFrame];
		final length = range.end - range.start;
		return length <= 0 ? 1 : Math.max(0, Math.min(1, (frame - range.start) / length));
	}

	/**
	 * Jumps to the first frame of a frame label inside the current animation.
	 * @return False when the current animation has no such label.
	 */
	public function seekLabel(label:String):Bool
	{
		if (!isAnimate || _curAnim == null)
			return false;
		final curAnim:FlxAnimateAnimation = cast _curAnim;
		final range = curAnim.timeline?.getFrameLabelRange(label);
		if (range == null)
			return false;
		final index = curAnim.frames.indexOf(range.start);
		if (index < 0)
			return false;
		_curAnim.curFrame = index;
		return true;
	}

	/**
	 * Adds a new animation to the sprite, requires to be loaded with a Texture Atlas.
	 *
	 * @param name			What this animation should be called (e.g. `"run"`).
	 * @param label			Frame label tag to load the animation from.
	 * @param frameRate		The speed in frames per second that the animation should play at (e.g. `40` fps), leave ``null`` to use the default framerate.
	 * @param looped		Whether or not the animation is looped or just plays once.
	 * @param flipX			Whether the frames should be flipped horizontally.
	 * @param flipY			Whether the frames should be flipped vertically.
	 * @param timeline		Optional, ``Timeline`` object used to add the frame labels from.
	 */
	public function addByFrameLabel(name:String, label:String, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool, ?flipY:Bool, ?timeline:Timeline):Void
	{
		if (!hasAnimateAtlas)
		{
			FlxG.log.warn('Sprite is not loaded with a texture atlas.');
			return;
		}

		var usedTimeline = timeline ?? getDefaultTimeline();
		var foundFrames = findFrameLabelIndices(label, usedTimeline);

		if (foundFrames.length <= 0)
		{
			var collectionTimelines = getCollectionTimelines();
			if (collectionTimelines.length > 0)
			{
				for (timeline in collectionTimelines)
				{
					var newFrames = findFrameLabelIndices(label, timeline);
					if (newFrames.length > 0)
					{
						FlxG.log.notice('Found frame label "${label}" in timeline "${timeline.name}" from texture atlas "${timeline.parent.path}".');
						foundFrames = newFrames;
						usedTimeline = timeline;
						break;
					}
				}
			}
			else
			{
				FlxG.log.warn('No frames found with label "$label" in timeline "${usedTimeline.name}".');
				return;
			}
		}

		frameRate ??= getDefaultFramerate();

		var anim = new FlxAnimateAnimation(this, name, foundFrames, frameRate, looped, flipX, flipY);
		anim.timeline = usedTimeline;
		_animations.set(name, anim);
	}

	/**
	 * Adds a new animation to the sprite, requires to be loaded with a Texture Atlas.
	 *
	 * @param name 			What this animation should be called (e.g. `"run"`).
	 * @param label 		Frame label tag to load the animation from.
	 * @param indices		An array of numbers indicating what frames to play in what order (e.g. `[0, 1, 2]`).
	 * @param frameRate 	The speed in frames per second that the animation should play at (e.g. `40` fps), leave ``null`` to use the default framerate.
	 * @param looped 		Whether or not the animation is looped or just plays once.
	 * @param flipX 		Whether the frames should be flipped horizontally.
	 * @param flipY 		Whether the frames should be flipped vertically.
	 * @param timeline 		Optional, ``Timeline`` object used to add the frame labels from.
	 */
	public function addByFrameLabelIndices(name:String, label:String, indices:Array<Int>, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool, ?flipY:Bool,
			?timeline:Timeline)
	{
		if (!hasAnimateAtlas)
		{
			FlxG.log.warn('Sprite is not loaded with a texture atlas.');
			return;
		}

		var usedTimeline = timeline ?? getDefaultTimeline();
		var foundFrames:Array<Int> = findFrameLabelIndices(label, usedTimeline);
		var useableFrames:Array<Int> = [];

		if (foundFrames.length <= 0)
		{
			var collectionTimelines = getCollectionTimelines();
			if (collectionTimelines.length > 0)
			{
				for (timeline in collectionTimelines)
				{
					var newFrames = findFrameLabelIndices(label, timeline);
					if (newFrames.length > 0)
					{
						FlxG.log.notice('Found frame label "${label}" in timeline "${timeline.name}" from texture atlas "${timeline.parent.path}".');
						foundFrames = newFrames;
						usedTimeline = timeline;
						break;
					}
				}
			}
		}

		for (index in indices)
		{
			var frameIndex:Null<Int> = foundFrames[index];
			if (frameIndex != null)
				useableFrames.push(frameIndex);
		}

		if (useableFrames.length <= 0)
		{
			FlxG.log.warn('No frames useable with label "$label" and indices $indices in timeline "${usedTimeline.name}".');
			return;
		}

		frameRate ??= getDefaultFramerate();

		var anim = new FlxAnimateAnimation(this, name, useableFrames, frameRate, looped, flipX, flipY);
		anim.timeline = usedTimeline;
		_animations.set(name, anim);
	}

	/**
	 * Adds a new animation to the sprite, requires to be loaded with a Texture Atlas.
	 *
	 * @param name 			What this animation should be called (e.g. `"run"`).
	 * @param timeline 		``Timeline`` object used to add the animation from.
	 * @param frameRate 	The speed in frames per second that the animation should play at (e.g. `40` fps), leave ``null`` to use the default framerate.
	 * @param looped 		Whether or not the animation is looped or just plays once.
	 * @param flipX 		Whether the frames should be flipped horizontally.
	 * @param flipY 		Whether the frames should be flipped vertically.
	 */
	public function addByTimeline(name:String, timeline:Timeline, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool, ?flipY:Bool):Void
	{
		if (!hasAnimateAtlas)
		{
			FlxG.log.warn('Sprite is not loaded with a texture atlas.');
			return;
		}

		addByTimelineIndices(name, timeline, [for (i in 0...timeline.frameCount) i], frameRate, looped, flipX, flipY);
	}

	/**
	 * Adds a new animation to the sprite, requires to be loaded with a Texture Atlas.
	 *
	 * @param name 			What this animation should be called (e.g. `"run"`).
	 * @param timeline 		``Timeline`` object used to add the animation from.
	 * @param indices		An array of numbers indicating what frames to play in what order (e.g. `[0, 1, 2]`).
	 * @param frameRate 	The speed in frames per second that the animation should play at (e.g. `40` fps), leave ``null`` to use the default framerate.
	 * @param looped 		Whether or not the animation is looped or just plays once.
	 * @param flipX 		Whether the frames should be flipped horizontally.
	 * @param flipY 		Whether the frames should be flipped vertically.
	 */
	public function addByTimelineIndices(name:String, timeline:Timeline, indices:Array<Int>, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool,
			?flipY:Bool):Void
	{
		if (!hasAnimateAtlas)
		{
			FlxG.log.warn('Sprite is not loaded with a texture atlas.');
			return;
		}

		frameRate ??= getDefaultFramerate();
		var anim = new FlxAnimateAnimation(this, name, indices, frameRate, looped, flipX, flipY);
		anim.timeline = timeline;
		_animations.set(name, anim);
	}

	/**
	 * Adds a new animation to the sprite, requires to be loaded with a Texture Atlas.
	 *
	 * @param name 			What this animation should be called (e.g. `"run"`).
	 * @param symbolName 	Name of the symbol used to add the animation from.
	 * @param frameRate 	The speed in frames per second that the animation should play at (e.g. `40` fps), leave ``null`` to use the default framerate.
	 * @param looped 		Whether or not the animation is looped or just plays once.
	 * @param flipX 		Whether the frames should be flipped horizontally.
	 * @param flipY 		Whether the frames should be flipped vertically.
	 */
	public function addBySymbol(name:String, symbolName:String, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool, ?flipY:Bool):Void
	{
		if (!hasAnimateAtlas)
		{
			FlxG.log.warn('Sprite is not loaded with a texture atlas.');
			return;
		}

		var symbol = _animate.library.getSymbol(symbolName);
		if (symbol == null)
		{
			FlxG.log.warn('Symbol not found with name "$symbolName"');
			return;
		}

		frameRate ??= getDefaultFramerate();

		var anim = new FlxAnimateAnimation(this, name, [for (i in 0...symbol.timeline.frameCount) i], frameRate, looped, flipX, flipY);
		anim.timeline = symbol.timeline;
		_animations.set(name, anim);
	}

	/**
	 * Adds a new animation to the sprite, requires to be loaded with a Texture Atlas.
	 *
	 * @param name 			What this animation should be called (e.g. `"run"`).
	 * @param symbolName 	Name of the symbol used to add the animation from.
	 * @param indices		An array of numbers indicating what frames to play in what order (e.g. `[0, 1, 2]`).
	 * @param frameRate 	The speed in frames per second that the animation should play at (e.g. `40` fps), leave ``null`` to use the default framerate.
	 * @param looped 		Whether or not the animation is looped or just plays once.
	 * @param flipX 		Whether the frames should be flipped horizontally.
	 * @param flipY 		Whether the frames should be flipped vertically.
	 */
	public function addBySymbolIndices(name:String, symbolName:String, indices:Array<Int>, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool, ?flipY:Bool):Void
	{
		if (!hasAnimateAtlas)
		{
			FlxG.log.warn('Sprite is not loaded with a texture atlas.');
			return;
		}

		var symbol = _animate.library.getSymbol(symbolName);
		if (symbol == null)
		{
			FlxG.log.warn('Symbol not found with name "$symbolName"');
			return;
		}

		frameRate ??= getDefaultFramerate();

		var anim = new FlxAnimateAnimation(this, name, indices, frameRate, looped, flipX, flipY);
		anim.timeline = symbol.timeline;
		_animations.set(name, anim);
	}

	/**
	 * Adds a new animation to the sprite, requires to be loaded with a Texture Atlas.
	 *
	 * @param name 			What this animation should be called (e.g. `"run"`).
	 * @param element 		``Element`` object used to add the animation from.
	 * @param frameRate 	The speed in frames per second that the animation should play at (e.g. `40` fps), leave ``null`` to use the default framerate.
	 * @param looped 		Whether or not the animation is looped or just plays once.
	 * @param flipX 		Whether the frames should be flipped horizontally.
	 * @param flipY 		Whether the frames should be flipped vertically.
	 */
	public function addByElement(name:String, element:Element, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool, ?flipY:Bool):Void
	{
		if (!hasAnimateAtlas)
		{
			FlxG.log.warn('Sprite is not loaded with a texture atlas.');
			return;
		}

		var elementLength:Int = switch (element.elementType)
		{
			case ATLAS | TEXT: 1;
			default: element.toSymbolInstance().libraryItem.timeline.frameCount;
		}

		var timeline = new Timeline(null, _animate.library, "_element_");
		var keyframe = timeline.addNewLayer("", elementLength).getFrameAtIndex(0);
		keyframe.add(element);
		timeline.refresh();

		frameRate ??= getDefaultFramerate();

		var anim = new FlxAnimateAnimation(this, name, [for (i in 0...timeline.frameCount) i], frameRate, looped, flipX, flipY);
		anim.timeline = timeline;
		_animations.set(name, anim);
	}

	/**
	 * Adds a new animation to the sprite, requires to be loaded with a Texture Atlas.
	 *
	 * @param name 			What this animation should be called (e.g. `"run"`).
	 * @param element 		``Element`` object used to add the animation from.
	 * @param indices		An array of numbers indicating what frames to play in what order (e.g. `[0, 1, 2]`).
	 * @param frameRate 	The speed in frames per second that the animation should play at (e.g. `40` fps), leave ``null`` to use the default framerate.
	 * @param looped 		Whether or not the animation is looped or just plays once.
	 * @param flipX 		Whether the frames should be flipped horizontally.
	 * @param flipY 		Whether the frames should be flipped vertically.
	 */
	public function addByElementIndices(name:String, element:Element, indices:Array<Int>, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool, ?flipY:Bool):Void
	{
		if (!hasAnimateAtlas)
		{
			FlxG.log.warn('Sprite is not loaded with a texture atlas.');
			return;
		}

		var elementLength:Int = switch (element.elementType)
		{
			case ATLAS | TEXT: 1;
			default: element.toSymbolInstance().libraryItem.timeline.frameCount;
		}

		var timeline = new Timeline(null, _animate.library, "_element_");
		var keyframe = timeline.addNewLayer("", elementLength).getFrameAtIndex(0);
		keyframe.add(element);
		timeline.refresh();

		frameRate ??= getDefaultFramerate();

		var anim = new FlxAnimateAnimation(this, name, indices, frameRate, looped, flipX, flipY);
		anim.timeline = timeline;
		_animations.set(name, anim);
	}

	/**
	 * Gets the list of indices of a frame label to be found from a timeline.
	 *
	 * @param label Frame label tag to find the indices of.
	 * @param timeline Optional, ``Timeline`` object used to check the labels from, defaults to the main Texture Atlas document timeline.
	 * @return Array of ``Int`` indices of the frame label, empty if none were found.
	 */
	public function findFrameLabelIndices(label:String, ?timeline:Timeline):Array<Int>
	{
		var mainTimeline = timeline ?? getDefaultTimeline();
		return mainTimeline.findFrameLabelIndices(label);
	}

	public function hasFrameLabel(label:String):Bool
	{
		if (!hasAnimateAtlas)
			return false;
		if (getDefaultTimeline().hasFrameLabel(label))
			return true;
		for (timeline in getCollectionTimelines())
		{
			if (timeline.hasFrameLabel(label))
				return true;
		}
		return false;
	}

	public function hasSymbol(symbolName:String):Bool
	{
		return hasAnimateAtlas && _animate.library.existsSymbol(symbolName);
	}

	public function getFrameLabels():Array<String>
	{
		return hasAnimateAtlas ? _animate.library.getFrameLabels() : [];
	}

	public function listSymbols():Array<String>
	{
		return hasAnimateAtlas ? _animate.library.listSymbols() : [];
	}

	public function addByFrameLabelIfFound(name:String, label:String, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool, ?flipY:Bool):Bool
	{
		if (!hasFrameLabel(label))
			return false;
		addByFrameLabel(name, label, frameRate, looped, flipX, flipY);
		return exists(name);
	}

	public function addBySymbolIfFound(name:String, symbolName:String, ?frameRate:Float, ?looped:Bool = true, ?flipX:Bool, ?flipY:Bool):Bool
	{
		if (!hasSymbol(symbolName))
			return false;
		addBySymbol(name, symbolName, frameRate, looped, flipX, flipY);
		return exists(name);
	}

	public function playFrameLabel(label:String, force:Bool = false, ?looped:Bool = false, ?frameRate:Float):Bool
	{
		if (!exists(label) && !addByFrameLabelIfFound(label, label, frameRate, looped))
			return false;
		play(label, force);
		return true;
	}

	public function playSymbol(symbolName:String, force:Bool = false, ?looped:Bool = false, ?frameRate:Float):Bool
	{
		if (!exists(symbolName) && !addBySymbolIfFound(symbolName, symbolName, frameRate, looped))
			return false;
		play(symbolName, force);
		return true;
	}

	public var currentFrameLabel(get, never):String;

	function get_currentFrameLabel():String
	{
		if (!isAnimate || _animate.timeline == null)
			return "";
		return _animate.timeline.getFrameLabelAtIndex(_animate.timeline.currentFrame);
	}

	public function addAllFrameLabels(?frameRate:Float, ?looped:Bool = false):Array<String>
	{
		var added:Array<String> = [];
		for (label in getFrameLabels())
		{
			if (exists(label))
				continue;
			if (addByFrameLabelIfFound(label, label, frameRate, looped))
				added.push(label);
		}
		return added;
	}

	override function set_frameIndex(frame:Int):Int
	{
		if (!isAnimate)
			return super.set_frameIndex(frame);

		var curAnim:Null<FlxAnimateAnimation> = cast _curAnim;
		if (curAnim != null)
		{
			final numFrames = #if (flixel >= "5.4.0") numFrames #else curAnim.timeline.frameCount #end;
			if (numFrames > 0)
			{
				frame = frame % numFrames;

				_animate.timeline = curAnim.timeline;
				_animate.timeline.currentFrame = frame;
				_animate.timeline.signalFrameChange(frame, this);
				if (_animate.checkRenderTexture())
					_animate._renderTextureDirty = true;
				frameIndex = frame;
				updateTimelineBounds();
				fireCallback();
			}
		}

		return frameIndex;
	}

	/**
	 * Internal FlxFrame used to fake out current frame data for FlxSprite
	 * functions that are unavailable to override for FlxAnimate.
	 */
	var animateFrame:FlxFrame;

	@:allow(animate.FlxAnimate)
	function updateTimelineBounds():Void
	{
		if (animateFrame == null)
		{
			@:privateAccess // FlxFrame constructor used to be private
			animateFrame = new FlxFrame(_animate.graphic);
			animateFrame.frame = FlxRect.get();
		}

		@:privateAccess
		var bounds = _animate.timeline._bounds;
		animateFrame.parent = _animate.graphic;
		animateFrame.sourceSize.set(bounds.width, bounds.height);

		if (_animate.applyStageMatrix)
		{
			animateFrame.sourceSize.x *= _animate.library.matrix.a;
			animateFrame.sourceSize.y *= _animate.library.matrix.d;
		}

		animateFrame.frame.copyFrom(bounds);
		animateFrame.uv.set(0, 0, bounds.width, bounds.height);

		_animate.frame = animateFrame;
	}

	override function play(animName:String, force:Bool = false, reversed:Bool = false, frame:Int = 0)
	{
		var anim = _animations.get(animName);
		final blendTime:Float = pendingBlend > 0 ? pendingBlend : autoCrossfade;
		if (blendTime > 0 && anim != null && anim is FlxAnimateAnimation && curAnim != null && isAnimate && (force || curAnim.name != animName))
			_animate.startBlend(blendTime);

		if (anim != null)
		{
			@:privateAccess
			_animate.isAnimate = anim is FlxAnimateAnimation;
		}

		super.play(animName, force, reversed, frame);

		if (anim != null && curAnim == anim)
		{
			final speed = animSpeeds.get(animName);
			if (speed != null)
				curAnim.timeScale = speed;
		}
	}

	/**
	 * Wether the sprite is currently displaying a Texture Atlas animation or not.
	 */
	var isAnimate(get, never):Bool;

	/**
	 * Wether the sprite is loaded with a Texture Atlas.
	 * It's important to use this variable internally as to avoid errors, if the Texture Atlas is
	 * combined with other Flixel atlases, such as Sparrow.
	 */
	var hasAnimateAtlas(get, never):Bool;

	/**
	 * The default framerate of the Texture Atlas document.
	 * @return Float value of the framerate, ``0.0`` if the sprite isn't loaded with a Texture Atlas.
	 */
	public inline function getDefaultFramerate():Float
		return hasAnimateAtlas ? _animate.library.frameRate : 0.0;

	/**
	 * The default timeline of the Texture Atlas document.
	 * @return Default ``Timeline`` object, ``null`` if the sprite isn't loaded with a Texture Atlas.
	 */
	public inline function getDefaultTimeline():Timeline
		return hasAnimateAtlas ? _animate.library.timeline : null;

	/**
	 * The collection of extra main timelines merged to the Texture Atlas.
	 * @return An array of ``Timeline`` object, empty if the sprite isn't loaded with a Texture Atlas.
	 */
	public inline function getCollectionTimelines():Array<Timeline>
		return hasAnimateAtlas ? [for (collection in _animate.library.addedCollections) collection.timeline] : [];

	var _animate(get, never):FlxAnimate;

	inline function get__animate():FlxAnimate
		return cast _sprite;

	inline function get_isAnimate():Bool
		return _animate.isAnimate;

	inline function get_hasAnimateAtlas():Bool
		return _animate.library != null;

	override function destroy()
	{
		super.destroy();
		animateFrame = FlxDestroyUtil.destroy(animateFrame);
		FlxDestroyUtil.destroy(onFrameLabel);
		labelEvents.clear();
		animSpeeds.clear();
	}
}

class FlxAnimateAnimation extends FlxAnimation
{
	public var timeline:Timeline;

	#if (flixel >= "5.3.0")
	override function getCurrentFrameDuration():Float
	{
		return frameDuration;
	}
	#end

	override function destroy()
	{
		super.destroy();
		timeline = null;
	}
}
