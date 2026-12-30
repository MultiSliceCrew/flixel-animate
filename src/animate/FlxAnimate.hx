package animate;

import animate.FlxAnimateController.FlxAnimateAnimation;
import animate.FlxAnimateFrames.FlxAnimateSettings;
import animate.internal.AnimateDrawCommand;
import animate.internal.FilterRenderer;
import animate.internal.Frame;
import animate.internal.StageBG;
import animate.internal.Timeline;
import animate.internal.elements.SymbolInstance;
import flixel.FlxCamera;
import flixel.FlxG;
import flixel.FlxSprite;
import flixel.graphics.frames.FlxFrame;
import flixel.graphics.frames.FlxFramesCollection;
import flixel.math.FlxAngle;
import flixel.math.FlxMatrix;
import flixel.math.FlxPoint;
import flixel.math.FlxRect;
import flixel.system.FlxAssets.FlxGraphicAsset;
import flixel.util.FlxColor;
import flixel.util.FlxDestroyUtil;
import haxe.io.Path;
import openfl.display.BitmapData;
import openfl.geom.Matrix;

using flixel.util.FlxColorTransformUtil;

#if !flash
import animate.internal.RenderTexture;
#end
#if FLX_DEBUG
import flixel.FlxBasic;
#end

/**
 * Fuck you, Adobe.
 */
class FlxAnimate extends FlxSprite
{
	/**
	 * Whether to draw the hitboxes of limbs in a Texture Atlas animation.
	 */
	public static var drawDebugLimbs:Bool = false;

	/**
	 * Whether to draw the pivot points of limbs in a Texture Atlas animation.
	 */
	public static var drawDebugPivot:Bool = false;

	/**
	 * Change the skew of your sprite's graphic.
	 */
	public var skew(default, null):FlxPoint;

	/**
	 * Class that handles adding and playing animations on this sprite.
	 * Can be interchanged or act as a replacement of ``animation``.
	 * Only exists as a way to access missing add animation functions for Texture Atlas.
	 */
	public var anim(default, set):FlxAnimateController = null;

	/**
	 * Class that contains all the animation data for a Texture Atlas.
	 * Can be used to get symbol items, timelines, etc.
	 */
	public var library(default, null):FlxAnimateFrames;

	/**
	 * Whether the sprite is currently handling a Texture Atlas animation or not.
	 */
	public var isAnimate(default, null):Bool = false;

	/**
	 * Current ``Timeline`` object being rendered from a Texture Atlas animation.
	 */
	public var timeline(default, null):Timeline;

	/**
	 * Whether to apply the stage matrix of the Texture Atlas.
	 * It also makes the sprite render with the bounds from Animate.
	 *
	 * Take note that these bounds may not be accurate to flixel positions.
	 */
	public var applyStageMatrix(default, set):Bool = false;

	/**
	 * Wether to apply the stage matrix of the Texture Atlas before or after FlxSprite calculations.
	 * Changes the behaviour of a sprite in relation to the position, scale and rotation of the matrix.
	 *
	 * When set to ``false`` the stage matrix will apply before other FlxSprite matrix calculations,
	 * as if the symbol was contained inside of the sprite.
	 *
	 * When set to ``true`` the stage matrix will apply after FlxSprite matrix calculations,
	 * as if the sprite was contained inside of the symbol.
	 */
	public var postStageMatrixApply:Bool = false;

	/**
	 * Whether to render the colored background rectangle found in Adobe Animate.
	 * Only available for Texture Atlases exported using BetterTextureAtlas.
	 * @see https://github.com/Dot-Stuff/BetterTextureAtlas
	 */
	public var renderStage:Bool = false;

	/**
	 * Whether to internally use a render texture when drawing the Texture Atlas.
	 * This flattens all of the limbs into a single graphic, making effects such as alpha or shaders apply to
	 * the entire sprite instead of individual limbs.
	 * Only supported on targets that use `renderTile`.
	 */
	public var useRenderTexture:Bool = false;

	/**
	 * Skips whole symbols that are outside the camera, using their cached bounds.
	 * Saves time on big atlases where only part of the sprite is on screen.
	 * Single limbs are always culled, with or without this.
	 */
	public var cullSymbols:Bool = false;

	/**
	 * How many atlas pieces this sprite drew during its last `draw`, for every camera.
	 */
	@:allow(animate.internal.elements.AtlasInstance)
	public var limbDraws(default, null):Int = 0;

	/**
	 * How many symbols `cullSymbols` skipped during the last `draw`.
	 */
	@:allow(animate.internal.elements.SymbolInstance)
	public var culledSymbols(default, null):Int = 0;

	/**
	 * Whether the old animation is still fading out after a crossfade.
	 */
	public var isBlending(get, never):Bool;

	/**
	 * How far the current crossfade is, from `0` to `1`. `1` when there is none.
	 */
	public var blendProgress(get, never):Float;

	var debugWatched:Bool = false;

	var _blendTimeline:Null<Timeline> = null;
	var _blendFrame:Int = 0;
	var _blendTime:Float = 0;
	var _blendDuration:Float = 0;
	final _blendSavedMatrix:FlxMatrix = new FlxMatrix();
	var _blendCamera:Null<FlxCamera> = null;
	var _blendScrollX:Float = 0;
	var _blendScrollY:Float = 0;

	final _lastDrawMatrix:FlxMatrix = new FlxMatrix();
	var _lastDrawCamera:Null<FlxCamera> = null;
	var _lastDrawScrollX:Float = 0;
	var _lastDrawScrollY:Float = 0;
	var _lastDrawTimeline:Null<Timeline> = null;
	var _lastDrawFrame:Int = -1;

	static final _blendTransform:openfl.geom.ColorTransform = new openfl.geom.ColorTransform();
	static final _blendMatrix:FlxMatrix = new FlxMatrix();

	#if !flash
	var _renderTexture:RenderTexture;
	#end
	var _renderTextureDirty:Bool = true;

	/**
	 * Creates a `FlxAnimate` at a specified position with a specified one-frame graphic or Texture Atlas path.
	 * If none is provided, a 16x16 image of the HaxeFlixel logo is used.
	 *
	 * @param   x               The initial X position of the sprite.
	 * @param   y               The initial Y position of the sprite.
	 * @param   simpleGraphic   (OPTIONAL) The graphic or Texture Atlas you want to display.
	 * @param	settings		(OPTIONAL) The settings used to load the Texture Atlas from ``simpleGraphic``.
	 *
	 */
	public function new(?x:Float = 0, ?y:Float = 0, ?simpleGraphic:FlxGraphicAsset, ?settings:FlxAnimateSettings)
	{
		_drawCommand = new AnimateDrawCommand();

		var loadedAnimateAtlas:Bool = false;
		if (simpleGraphic != null && simpleGraphic is String)
		{
			if (Path.extension(simpleGraphic).length == 0)
				loadedAnimateAtlas = true;
		}

		super(x, y, loadedAnimateAtlas ? null : simpleGraphic);

		#if flash
		// texture atlases are so complex that you should just render them normally on blit
		useFramePixels = false;
		#end

		if (loadedAnimateAtlas)
			frames = FlxAnimateFrames.fromAnimate(simpleGraphic, null, null, null, false, settings);
	}

	override function initVars()
	{
		super.initVars();
		anim = new FlxAnimateController(this);
		skew = new FlxPoint();
		animation = anim;
	}

	override function set_frames(frames:FlxFramesCollection):FlxFramesCollection
	{
		isAnimate = (frames != null) && (frames is FlxAnimateFrames);

		var resultFrames = super.set_frames(frames);

		stopBlend();
		_lastDrawCamera = null;
		_lastDrawTimeline = null;

		if (isAnimate)
		{
			library = cast frames;
			timeline = library.timeline;
			final curApplyStageMatrix:Bool = this.applyStageMatrix;
			set_applyStageMatrix(curApplyStageMatrix); // Update timeline bounds
			resetHelpers();
		}
		else
		{
			library = null;
			timeline = null;
		}

		return resultFrames;
	}

	var _drawCommand:AnimateDrawCommand;

	override function draw():Void
	{
		_drawFrameCount++;
		_trackedDrawOrder = 0;
		limbDraws = 0;
		culledSymbols = 0;
		if (!isAnimate)
		{
			super.draw();
			return;
		}

		if (alpha <= 0.0 || Math.abs(scale.x) <= 0.0 || Math.abs(scale.y) <= 0.0)
			return;

		for (camera in #if (flixel >= "5.7.0") this.getCamerasLegacy() #else this.cameras #end)
		{
			if (!camera.visible || !camera.exists || !isOnScreen(camera))
				continue;

			drawAnimate(camera);

			#if FLX_DEBUG
			FlxBasic.visibleCount++;
			#end
		}

		#if FLX_DEBUG
		if (FlxG.debugger.drawDebug)
			drawDebug();
		#end
	}

	function checkRenderTexture():Bool
	{
		#if flash
		return false;
		#else
		return isAnimate && useRenderTexture && (alpha != 1 || shader != null || (blend != null && blend != NORMAL) || clipRect != null);
		#end
	}

	/**
	 * Set by `getScreenBounds` after it builds the draw matrix for a camera.
	 * `draw` culls with `isOnScreen` right before calling `drawAnimate` for the same camera,
	 * so the matrix in `_matrix` can be reused instead of rebuilding the whole chain a second time.
	 */
	var _drawMatrixFromCull:Bool = false;
	var _drawMatrixCamera:FlxCamera = null;

	/**
	 * Prepares `_matrix` for `drawAnimate`, reusing the cull pass matrix when it is still valid.
	 * @return True if the matrix was reused, false if it was rebuilt from scratch.
	 */
	function prepareAnimateDrawMatrix(matrix:FlxMatrix, camera:FlxCamera, bounds:FlxRect, willUseRenderTexture:Bool):Bool
	{
		final reuse = _drawMatrixFromCull && _drawMatrixCamera == camera && !isPixelPerfectRender(camera);
		_drawMatrixFromCull = false;
		_drawMatrixCamera = null;

		if (reuse)
		{
			if (!willUseRenderTexture)
			{
				matrix.tx -= bounds.x * matrix.a + bounds.y * matrix.c;
				matrix.ty -= bounds.x * matrix.b + bounds.y * matrix.d;
			}
			return true;
		}

		matrix.identity();
		if (!willUseRenderTexture)
			matrix.translate(-bounds.x, -bounds.y);

		prepareAnimateMatrix(matrix, camera, bounds);
		return false;
	}

	#if !flash
	public var baked(default, null):Null<FlxAnimateBaker.BakedAtlas> = null;

	public var useBaked:Bool = true;

	public var bakedDraws(default, null):Int = 0;

	public function bake(?animations:Array<String>, scale:Float = 1):Int
	{
		unbake();
		if (!isAnimate)
			return 0;
		final previousFrame:Int = animation.frameIndex;
		baked = FlxAnimateBaker.bake(this, animations, scale);
		if (timeline != null && previousFrame >= 0 && previousFrame < timeline.frameCount)
			timeline.currentFrame = previousFrame;
		return baked != null ? baked.frameCount : 0;
	}

	public function unbake():Void
	{
		baked = FlxDestroyUtil.destroy(baked);
		bakedDraws = 0;
	}

	public var isBaked(get, never):Bool;

	inline function get_isBaked():Bool
	{
		return baked != null;
	}

	function drawBaked(camera:FlxCamera, bounds:FlxRect):Bool
	{
		if (baked == null || !useBaked || hasSymbolOverrides || renderStage)
			return false;
		final entry = baked.get(timeline, animation.frameIndex);
		if (entry == null)
			return false;
		final matrix = _matrix;
		prepareAnimateDrawMatrix(matrix, camera, bounds, true);
		final local = _bakedMatrix;
		local.identity();
		local.scale(1 / entry.scale, 1 / entry.scale);
		local.translate(entry.x - bounds.x, entry.y - bounds.y);
		local.concat(matrix);
		camera.drawPixels(entry.frame, null, local, colorTransform, blend, antialiasing, shader);
		bakedDraws++;
		return true;
	}

	static final _bakedMatrix:FlxMatrix = new FlxMatrix();
	#end

	function drawAnimate(camera:FlxCamera):Void
	{
		@:privateAccess
		var bounds = timeline._bounds;

		#if !flash
		timeline.currentFrame = animation.frameIndex;
		if (drawBaked(camera, bounds))
		{
			drawBlend(camera);
			return;
		}
		#end

		final willUseRenderTexture = checkRenderTexture();
		final matrix = _matrix;

		prepareAnimateDrawMatrix(matrix, camera, bounds, willUseRenderTexture);

		if (renderStage)
			drawStage(camera);

		final command = _drawCommand;
		command.parentSprite = this;
		command.transform = colorTransform;
		command.blend = blend;
		command.antialiasing = antialiasing;
		command.shader = shader;
		command.onSymbolDraw = onSymbolDraw;

		timeline.currentFrame = animation.frameIndex;

		#if !flash
		if (willUseRenderTexture)
		{
			setupRenderTexture(camera, bounds, command, matrix);
			drawRenderTexture(camera, matrix);
		}
		else
		#end
		{
			if (animate.internal.Tween.usesFraction)
				animate.internal.Tween.frameFraction = anim.frameFraction;

			timeline.draw(camera, matrix, command);
			animate.internal.Tween.frameFraction = 0;
			if (_lastDrawCamera == null || _lastDrawCamera == camera)
			{
				_lastDrawMatrix.copyFrom(matrix);
				_lastDrawCamera = camera;
				_lastDrawScrollX = camera.scroll.x;
				_lastDrawScrollY = camera.scroll.y;
				_lastDrawTimeline = timeline;
				_lastDrawFrame = animation.frameIndex;
			}
		}

		drawBlend(camera);
	}

	/**
	 * Starts fading out the frame shown now over `duration` seconds, drawn on top of whatever plays next.
	 * `FlxAnimateController.crossfade` calls this for you.
	 */
	public function startBlend(duration:Float):Void
	{
		// The old pose is drawn again with the exact matrix it had on its last frame,
		// so a different atlas, bounds or offset in the next animation cannot move it.
		if (!isAnimate || timeline == null || duration <= 0 || _lastDrawCamera == null || _lastDrawTimeline != timeline)
		{
			stopBlend();
			return;
		}
		_blendTimeline = _lastDrawTimeline;
		_blendFrame = _lastDrawFrame;
		_blendSavedMatrix.copyFrom(_lastDrawMatrix);
		_blendCamera = _lastDrawCamera;
		_blendScrollX = _lastDrawScrollX;
		_blendScrollY = _lastDrawScrollY;
		_blendTime = 0;
		_blendDuration = duration;
	}

	/**
	 * Ends a crossfade right away.
	 */
	public function stopBlend():Void
	{
		_blendTimeline = null;
		_blendCamera = null;
		_blendTime = 0;
		_blendDuration = 0;
	}

	inline function get_isBlending():Bool
	{
		return _blendTimeline != null;
	}

	function get_blendProgress():Float
	{
		return _blendTimeline == null || _blendDuration <= 0 ? 1 : Math.min(1, _blendTime / _blendDuration);
	}

	override function update(elapsed:Float):Void
	{
		super.update(elapsed);
		if (_blendTimeline != null)
		{
			_blendTime += elapsed;
			if (_blendTime >= _blendDuration)
				stopBlend();
		}
	}

	function drawBlend(camera:FlxCamera):Void
	{
		if (_blendTimeline == null || !isAnimate || timeline == null || camera != _blendCamera)
			return;
		final fade = 1 - blendProgress;
		if (fade <= 0)
			return;

		final matrix = _blendMatrix;
		matrix.copyFrom(_blendSavedMatrix);
		matrix.translate((_blendScrollX - camera.scroll.x) * scrollFactor.x, (_blendScrollY - camera.scroll.y) * scrollFactor.y);

		final transform = _blendTransform;
		AnimateDrawCommand.copyTransform(transform, colorTransform);
		transform.alphaMultiplier *= fade;

		final command = _drawCommand;
		command.parentSprite = this;
		command.transform = transform;
		command.blend = blend;
		command.antialiasing = antialiasing;
		command.shader = shader;
		command.onSymbolDraw = null;

		final current = timeline;
		final currentFrame = current.currentFrame;
		_blendTimeline.currentFrame = _blendFrame;
		_blendTimeline.draw(camera, matrix, command);
		current.currentFrame = currentFrame;
	}

	function setupRenderTexture(camera:FlxCamera, bounds:FlxRect, ?command:AnimateDrawCommand, matrix:FlxMatrix):Void
	{
		if (_renderTexture == null)
			_renderTexture = new RenderTexture(Math.ceil(bounds.width), Math.ceil(bounds.height));

		if (_renderTextureDirty)
		{
			if (command != null)
			{
				command.blend = NORMAL;
				command.shader = null;
				command.transform = null;
			}

			_renderTexture.init(Math.ceil(bounds.width), Math.ceil(bounds.height));
			_renderTexture.drawToCamera(renderRTT.bind(_, _, bounds, command));
			_renderTexture.render();
			_renderTextureDirty = false;
		}
	}

	function renderRTT(camera:FlxCamera, matrix:FlxMatrix, bounds:FlxRect, command:AnimateDrawCommand):Void
	{
		matrix.translate(-bounds.x, -bounds.y);
		timeline.draw(camera, matrix, command);
	}

	function drawRenderTexture(camera:FlxCamera, matrix:FlxMatrix):Void
	{
		_renderTexture.draw(this, camera, matrix, colorTransform, blend, antialiasing, shader, blendTarget);
	}

	public var onSymbolDraw:Null<(symbol:SymbolInstance, command:AnimateDrawCommand) -> Void>;

	function prepareAnimateMatrix(matrix:FlxMatrix, camera:FlxCamera, bounds:FlxRect):Void
	{
		if (checkFlipX())
		{
			matrix.scale(-1, 1);
			matrix.translate(bounds.width, 0);
		}

		if (checkFlipY())
		{
			matrix.scale(1, -1);
			matrix.translate(0, bounds.height);
		}

		prepareDrawMatrix(matrix, camera);
	}

	// I dont think theres a way to override the matrix without needing to do this lol
	#if (flixel >= "6.1.0")
	override function drawFrameComplex(frame:FlxFrame, camera:FlxCamera):Void
	#else
	override function drawComplex(camera:FlxCamera):Void
	#end
	{
		#if (flixel < "6.1.0") final frame = this._frame; #end
		final matrix = this._matrix; // TODO: Just use local?

		frame.prepareMatrix(matrix, FlxFrameAngle.ANGLE_0, checkFlipX(), checkFlipY());
		prepareDrawMatrix(matrix, camera);
		camera.drawPixels(frame, framePixels, matrix, colorTransform, blend, antialiasing, shader, blendTarget);
	}

	function prepareDrawMatrix(matrix:FlxMatrix, camera:FlxCamera):Void
	{
		final doStageMatrix:Bool = (isAnimate && applyStageMatrix);

		if (doStageMatrix)
		{
			if (postStageMatrixApply)
			{
				matrix.translate(timeline._bounds.x, timeline._bounds.y);
			}
			else
			{
				matrix.concat(library.matrix);
				matrix.translate(timeline._bounds.x * library.matrix.a, timeline._bounds.y * library.matrix.d);
			}
		}

		matrix.translate(-origin.x, -origin.y);
		matrix.scale(scale.x, scale.y);

		if (angle != 0)
		{
			updateTrig();
			matrix.rotateWithTrig(_cosAngle, _sinAngle);
		}

		if (skew.x != 0 || skew.y != 0)
		{
			updateSkew();
			matrix.concat(_skewMatrix);
		}

		if (doStageMatrix && postStageMatrixApply)
		{
			matrix.concat(library.matrix);
		}

		getScreenPosition(_point, camera);
		_point.x += origin.x - offset.x;
		_point.y += origin.y - offset.y;
		matrix.translate(_point.x, _point.y);

		if (isPixelPerfectRender(camera))
			preparePixelPerfectMatrix(matrix);
	}

	function preparePixelPerfectMatrix(matrix:FlxMatrix):Void
	{
		matrix.tx = Math.floor(matrix.tx);
		matrix.ty = Math.floor(matrix.ty);
	}

	var stageBg:StageBG;

	function drawStage(camera:FlxCamera):Void
	{
		if (stageBg == null)
			stageBg = new StageBG();

		stageBg.render(this, camera);
	}

	// semi stolen from FlxSkewedSprite
	static var _skewMatrix:FlxMatrix = new FlxMatrix();

	private inline function updateSkew():Void
	{
		_skewMatrix.setTo(1, Math.tan(skew.y * FlxAngle.TO_RAD), Math.tan(skew.x * FlxAngle.TO_RAD), 1, 0, 0);
	}

	private inline function set_applyStageMatrix(v:Bool):Bool
	{
		this.applyStageMatrix = v;

		// Like resetFrame() but for animate
		if (this.isAnimate)
			anim.updateTimelineBounds();

		return v;
	}

	override function set_clipRect(rect:FlxRect):FlxRect
	{
		if (!isAnimate)
			return super.set_clipRect(rect);

		if (rect != null)
			clipRect = rect.round();
		else
			clipRect = null;

		return rect;
	}

	#if (flixel >= "5.4.0")
	override function get_numFrames():Int
	{
		if (!isAnimate)
			return super.get_numFrames();

		@:privateAccess
		{
			if (animation._curAnim != null)
				return cast(animation._curAnim, FlxAnimateAnimation).timeline.frameCount;
		}

		return 0;
	}
	#end

	private function set_anim(newController:FlxAnimateController):FlxAnimateController
	{
		anim = newController;
		animation = anim;
		return newController;
	}

	override function updateFramePixels():BitmapData
	{
		if (!isAnimate)
			return super.updateFramePixels();

		if (timeline == null || !dirty)
			return framePixels;

		if (framePixels != null)
		{
			framePixels.dispose();
			framePixels.disposeImage();
		}

		@:privateAccess
		{
			final bounds = timeline._bounds;
			final flipX = checkFlipX();
			final flipY = checkFlipY();
			final mat = #if flash new Matrix() #else Matrix.__pool.get() #end;

			#if flash
			framePixels = FilterRenderer.getBitmap((cam, m) ->
			{
				m.concat(mat);
				timeline.draw(cam, m);
			}, bounds, false);
			#else
			framePixels = FilterRenderer.renderToBitmap((camera:FlxCamera, matrix:FlxMatrix) ->
			{
				Frame.__isDirtyCall = false;
				matrix.translate(-bounds.x, -bounds.y);
				matrix.concat(mat);

				camera.width = Math.ceil(bounds.width);
				camera.height = Math.ceil(bounds.height);

				timeline.currentFrame = animation.frameIndex;
				timeline.draw(camera, matrix);
				camera.render();

				if (camera.canvas.graphics.__bounds != null)
					camera.canvas.graphics.__bounds.setTo(0, 0, Math.ceil(bounds.width), Math.ceil(bounds.height));
			});
			Matrix.__pool.release(mat);
			#end
		}

		dirty = false;
		return framePixels;
	}

	#if (flixel >= "5.0.0")
	override function getScreenBounds(?rect:FlxRect, ?camera:FlxCamera):FlxRect
	{
		if (rect == null)
			rect = FlxRect.get();

		if (camera == null)
			camera = #if (flixel >= "6.0.0") getDefaultCamera() #else FlxG.camera #end;

		rect.set(0.0, 0.0, frameWidth, frameHeight);

		final matrix = this._matrix;
		matrix.identity();

		isAnimate ? prepareAnimateMatrix(matrix, camera, timeline._bounds) : prepareDrawMatrix(matrix, camera);

		_drawMatrixFromCull = isAnimate;
		_drawMatrixCamera = camera;

		if (isAnimate && renderStage)
		{
			final stageRect = this.library.stageRect;
			final stageMatrix = this.library.matrix;
			rect.union(FlxRect.weak(-timeline._bounds.x - stageMatrix.tx, -timeline._bounds.y - stageMatrix.ty, stageRect.width, stageRect.height));
		}

		Timeline.applyMatrixToRect(rect, matrix);

		return rect;
	}
	#end

	static var _frameBoundsMatrix:FlxMatrix = new FlxMatrix();

	public var symbolSwaps(default, null):Map<String, String> = [];
	public var hiddenSymbols(default, null):Map<String, Bool> = [];
	public var symbolColors(default, null):Map<String, openfl.geom.ColorTransform> = [];

	@:allow(animate.internal.elements.SymbolInstance)
	var hasSymbolOverrides(default, null):Bool = false;

	public function swapSymbol(original:String, replacement:String):Bool
	{
		if (library == null || !library.existsSymbol(replacement))
			return false;
		if (original == replacement)
			symbolSwaps.remove(original);
		else
			symbolSwaps.set(original, replacement);
		refreshSymbolOverrides();
		return true;
	}

	public function resetSymbol(original:String):Void
	{
		symbolSwaps.remove(original);
		refreshSymbolOverrides();
	}

	public function setSymbolVisible(name:String, visible:Bool):Void
	{
		if (visible)
			hiddenSymbols.remove(name);
		else
			hiddenSymbols.set(name, true);
		refreshSymbolOverrides();
	}

	public function isSymbolVisible(name:String):Bool
	{
		return !hiddenSymbols.exists(name);
	}

	public function setSymbolColor(name:String, color:FlxColor, ?alpha:Float):Void
	{
		final transform = new openfl.geom.ColorTransform(color.redFloat, color.greenFloat, color.blueFloat, alpha == null ? 1 : alpha);
		symbolColors.set(name, transform);
		refreshSymbolOverrides();
	}

	public function setSymbolTransform(name:String, transform:openfl.geom.ColorTransform):Void
	{
		if (transform == null)
			symbolColors.remove(name);
		else
			symbolColors.set(name, transform);
		refreshSymbolOverrides();
	}

	public function clearSymbolColor(name:String):Void
	{
		symbolColors.remove(name);
		refreshSymbolOverrides();
	}

	public function setSymbolAlpha(name:String, alpha:Float):Void
	{
		final current = symbolColors.get(name);
		final transform = current == null ? new openfl.geom.ColorTransform() : current;
		transform.alphaMultiplier = alpha;
		symbolColors.set(name, transform);
		refreshSymbolOverrides();
	}

	public function getSymbolTransform(name:String):Null<openfl.geom.ColorTransform>
	{
		return symbolColors.get(name);
	}

	final symbolTweens:Map<String, flixel.tweens.FlxTween> = [];

	public function tweenSymbolColor(name:String, color:FlxColor, duration:Float, ?alpha:Float, ?ease:Float->Float,
			?onComplete:Void->Void):flixel.tweens.FlxTween
	{
		final from = symbolColors.get(name);
		final start = from == null ? new openfl.geom.ColorTransform() : cloneTransform(from);
		final target = new openfl.geom.ColorTransform(color.redFloat, color.greenFloat, color.blueFloat, alpha == null ? start.alphaMultiplier : alpha);
		return tweenSymbolTransform(name, start, target, duration, ease, onComplete);
	}

	public function flashSymbol(name:String, color:FlxColor = FlxColor.WHITE, duration:Float = 0.3, ?ease:Float->Float, ?onComplete:Void->Void):flixel.tweens.FlxTween
	{
		final base = symbolColors.get(name);
		final rest = base == null ? new openfl.geom.ColorTransform() : cloneTransform(base);
		final start = cloneTransform(rest);
		start.redOffset = color.red;
		start.greenOffset = color.green;
		start.blueOffset = color.blue;
		start.redMultiplier = start.greenMultiplier = start.blueMultiplier = 0;
		return tweenSymbolTransform(name, start, rest, duration, ease, () ->
		{
			if (base == null)
				clearSymbolColor(name);
			if (onComplete != null)
				onComplete();
		});
	}

	public function tweenSymbolTransform(name:String, from:openfl.geom.ColorTransform, to:openfl.geom.ColorTransform, duration:Float, ?ease:Float->Float,
			?onComplete:Void->Void):flixel.tweens.FlxTween
	{
		cancelSymbolTween(name);
		final current = cloneTransform(from);
		symbolColors.set(name, current);
		refreshSymbolOverrides();
		final tween = flixel.tweens.FlxTween.num(0, 1, duration, {
			ease: ease,
			onComplete: (_) ->
			{
				symbolTweens.remove(name);
				if (onComplete != null)
					onComplete();
			}
		}, (t:Float) ->
		{
			current.redMultiplier = from.redMultiplier + (to.redMultiplier - from.redMultiplier) * t;
			current.greenMultiplier = from.greenMultiplier + (to.greenMultiplier - from.greenMultiplier) * t;
			current.blueMultiplier = from.blueMultiplier + (to.blueMultiplier - from.blueMultiplier) * t;
			current.alphaMultiplier = from.alphaMultiplier + (to.alphaMultiplier - from.alphaMultiplier) * t;
			current.redOffset = from.redOffset + (to.redOffset - from.redOffset) * t;
			current.greenOffset = from.greenOffset + (to.greenOffset - from.greenOffset) * t;
			current.blueOffset = from.blueOffset + (to.blueOffset - from.blueOffset) * t;
			current.alphaOffset = from.alphaOffset + (to.alphaOffset - from.alphaOffset) * t;
			if (symbolColors.get(name) != current)
				symbolColors.set(name, current);
			refreshSymbolOverrides();
		});
		symbolTweens.set(name, tween);
		return tween;
	}

	public function cancelSymbolTween(name:String):Void
	{
		final tween = symbolTweens.get(name);
		if (tween == null)
			return;
		tween.cancel();
		symbolTweens.remove(name);
	}

	static function cloneTransform(source:openfl.geom.ColorTransform):openfl.geom.ColorTransform
	{
		return new openfl.geom.ColorTransform(source.redMultiplier, source.greenMultiplier, source.blueMultiplier, source.alphaMultiplier, source.redOffset,
			source.greenOffset, source.blueOffset, source.alphaOffset);
	}

	public function clearSymbolOverrides():Void
	{
		for (tween in symbolTweens)
			tween.cancel();
		symbolTweens.clear();
		symbolSwaps.clear();
		hiddenSymbols.clear();
		symbolColors.clear();
		symbolFrames.clear();
		hasSymbolFrames = false;
		refreshSymbolOverrides();
	}

	/**
	 * Frames forced on nested symbols, by symbol name. A forced symbol stays on that frame
	 * instead of following the parent timeline, which is handy for faces or mouths.
	 */
	public var symbolFrames(default, null):Map<String, Int> = [];

	@:allow(animate.internal.elements.SymbolInstance)
	var hasSymbolFrames(default, null):Bool = false;

	public function setSymbolFrame(name:String, frame:Int):Void
	{
		symbolFrames.set(name, frame);
		hasSymbolFrames = true;
		markOverridesDirty();
	}

	/**
	 * Forces a nested symbol to the first frame of one of its own frame labels.
	 * @return False when the symbol or the label does not exist.
	 */
	public function setSymbolLabel(name:String, label:String):Bool
	{
		if (library == null || !library.existsSymbol(name))
			return false;
		final range = library.getSymbol(name).timeline.getFrameLabelRange(label);
		if (range == null)
			return false;
		setSymbolFrame(name, range.start);
		return true;
	}

	public function clearSymbolFrame(name:String):Void
	{
		symbolFrames.remove(name);
		hasSymbolFrames = symbolFrames.keys().hasNext();
		markOverridesDirty();
	}

	public function getSymbolLabels(name:String):Array<String>
	{
		if (library == null || !library.existsSymbol(name))
			return [];
		return library.getSymbol(name).timeline.getFrameLabels();
	}

	function markOverridesDirty():Void
	{
		#if !flash
		if (checkRenderTexture())
			_renderTextureDirty = true;
		#end
	}

	/**
	 * World positions of tracked symbols, updated every time the sprite draws.
	 * Use them to attach other sprites, like a muzzle flash, to a part of the animation.
	 */
	public var trackedSymbols(default, null):Map<String, FlxPoint> = [];

	final trackedMatrices:Map<String, FlxMatrix> = [];
	final trackedFrames:Map<String, Int> = [];
	final trackedItems:Map<String, animate.internal.SymbolItem> = [];
	final trackedItemFrames:Map<String, Int> = [];
	final trackedOrder:Map<String, Int> = [];
	var _trackedDrawOrder:Int = 0;

	@:allow(animate.internal.elements.SymbolInstance)
	var hasSymbolTracking(default, null):Bool = false;

	public function trackSymbol(name:String):Void
	{
		if (!trackedSymbols.exists(name))
		{
			trackedSymbols.set(name, FlxPoint.get(Math.NaN, Math.NaN));
			trackedMatrices.set(name, new FlxMatrix());
			trackedFrames.set(name, -1);
		}
		hasSymbolTracking = true;
	}

	public function untrackSymbol(name:String):Void
	{
		final point = trackedSymbols.get(name);
		if (point != null)
			point.put();
		trackedSymbols.remove(name);
		trackedMatrices.remove(name);
		trackedFrames.remove(name);
		trackedItems.remove(name);
		trackedItemFrames.remove(name);
		trackedOrder.remove(name);
		hasSymbolTracking = trackedSymbols.keys().hasNext();
	}

	/**
	 * The world position of a tracked symbol's pivot the last time it was drawn, or null when it
	 * was not drawn in the last frame. Starts tracking the symbol when it was not tracked yet.
	 */
	public function getSymbolPosition(name:String, ?result:FlxPoint):Null<FlxPoint>
	{
		if (!trackedSymbols.exists(name))
		{
			trackSymbol(name);
			return null;
		}
		if (trackedFrames.get(name) != _drawFrameCount)
			return null;
		final point = trackedSymbols.get(name);
		if (Math.isNaN(point.x))
			return null;
		return (result ?? FlxPoint.get()).copyFrom(point);
	}

	/**
	 * The full matrix of a tracked symbol in world space the last time it was drawn, so rotation and scale can be copied too.
	 */
	public function getSymbolMatrix(name:String, ?result:FlxMatrix):Null<FlxMatrix>
	{
		if (getSymbolPosition(name, _symbolPoint) == null)
			return null;
		final matrix = result ?? new FlxMatrix();
		matrix.copyFrom(trackedMatrices.get(name));
		return matrix;
	}

	public function getSymbolAngle(name:String):Float
	{
		final matrix = getSymbolMatrix(name, _symbolMatrix);
		return matrix == null ? 0 : Math.atan2(matrix.b, matrix.a) * FlxAngle.TO_DEG;
	}

	static final _symbolPoint:FlxPoint = new FlxPoint();
	static final _symbolMatrix:FlxMatrix = new FlxMatrix();

	var _drawFrameCount:Int = 0;

	@:allow(animate.internal.elements.SymbolInstance)
	function recordSymbol(name:String, symbol:SymbolInstance, parentMatrix:FlxMatrix, camera:FlxCamera):Void
	{
		final point = trackedSymbols.get(name);
		if (point == null || useRenderTexture)
			return;
		final matrix = trackedMatrices.get(name);
		matrix.copyFrom(symbol.matrix);
		matrix.concat(parentMatrix);
		final scrollX = camera.scroll.x * scrollFactor.x;
		final scrollY = camera.scroll.y * scrollFactor.y;
		matrix.tx += scrollX;
		matrix.ty += scrollY;
		final pivot = symbol.transformationPoint;
		point.set(matrix.transformX(pivot.x, pivot.y), matrix.transformY(pivot.x, pivot.y));
		trackedFrames.set(name, _drawFrameCount);
		if (symbol.libraryItem != null)
		{
			trackedItems.set(name, symbol.libraryItem);
			trackedItemFrames.set(name, symbol.libraryItem.timeline.currentFrame);
		}
		trackedOrder.set(name, _trackedDrawOrder++);
	}

	/**
	 * The world bounds of a tracked symbol the last time it was drawn, or null when it was not drawn in the last frame.
	 * Starts tracking the symbol when it was not tracked yet.
	 */
	public function getSymbolBounds(name:String, ?result:FlxRect):Null<FlxRect>
	{
		if (getSymbolPosition(name, _symbolPoint) == null)
			return null;
		final item = trackedItems.get(name);
		if (item == null)
			return null;
		final rect = result ?? FlxRect.get();
		return item.timeline.getBounds(trackedItemFrames.get(name), false, rect, trackedMatrices.get(name), true, true);
	}

	/**
	 * Whether a world point is inside the bounds of a tracked symbol, for touch or mouse input on parts of an animation.
	 */
	public function symbolOverlapsPoint(name:String, point:FlxPoint):Bool
	{
		final rect = getSymbolBounds(name, _symbolRect);
		final inside = rect != null && point.x >= rect.left && point.x <= rect.right && point.y >= rect.top && point.y <= rect.bottom;
		point.putWeak();
		return inside;
	}

	/**
	 * The tracked symbol drawn last, so on top, whose bounds contain the world point, or null.
	 */
	public function getSymbolAt(point:FlxPoint):Null<String>
	{
		var best:Null<String> = null;
		var bestOrder = -1;
		for (name in trackedSymbols.keys())
		{
			final rect = getSymbolBounds(name, _symbolRect);
			if (rect == null)
				continue;
			if (point.x < rect.left || point.x > rect.right || point.y < rect.top || point.y > rect.bottom)
				continue;
			final order = trackedOrder.get(name);
			if (order > bestOrder)
			{
				bestOrder = order;
				best = name;
			}
		}
		point.putWeak();
		return best;
	}

	static final _symbolRect:FlxRect = FlxRect.get();

	/**
	 * A short description of the loaded Texture Atlas: frame rate, timeline size, frame labels, symbols and animations.
	 */
	public function describe():String
	{
		if (library == null)
			return "No Texture Atlas loaded";
		final lines:Array<String> = [];
		lines.push('Frame rate: ${library.frameRate}');
		if (library.timeline != null)
		{
			lines.push('Main timeline: ${library.timeline.frameCount} frames, layers ${library.timeline.getLayerNames().join(", ")}');
			lines.push('Frame labels: ${library.timeline.getFrameLabels().join(", ")}');
		}
		final symbols = anim.listSymbols();
		symbols.sort((a, b) -> a < b ? -1 : (a > b ? 1 : 0));
		lines.push('Symbols (${symbols.length}): ${symbols.join(", ")}');
		lines.push('Animations: ${anim.getNameList().join(", ")}');
		return lines.join("\n");
	}

	function refreshSymbolOverrides():Void
	{
		hasSymbolOverrides = symbolSwaps.keys().hasNext() || hiddenSymbols.keys().hasNext() || symbolColors.keys().hasNext();
		#if !flash
		if (checkRenderTexture())
			_renderTextureDirty = true;
		#end
	}

	/**
	 * Returns the screen bounds of the current frame.
	 *
	 * @param rect		Optional, the rectangle used to input the final calculated values.
	 * @param camera	Optional, the camera to calculate bounds for, uses the default camera if ``null``.
	 * @return			``FlxRect`` with the current frame's screen bounds.
	 */
	public function getCurrentFrameBounds(?rect:FlxRect, ?camera:FlxCamera):FlxRect
	{
		if (!isAnimate)
			return getScreenBounds(rect, camera);

		if (camera == null)
			camera = #if (flixel >= "6.0.0") getDefaultCamera() #else FlxG.camera #end;

		final bounds = timeline._bounds;
		final matrix = _frameBoundsMatrix;
		matrix.identity();
		matrix.translate(-bounds.x, -bounds.y);
		prepareAnimateMatrix(matrix, camera, bounds);

		rect = timeline.getBounds(animation.frameIndex, false, rect, null, true, true);
		return Timeline.applyMatrixToRect(rect, matrix);
	}

	function getAnimateOrigin(?result:FlxPoint):FlxPoint
	{
		result ??= FlxPoint.get();
		result.set();

		if (isAnimate && applyStageMatrix)
		{
			var matrix = library.matrix;
			result.add(matrix.tx, matrix.ty);
			result.add(timeline._bounds.x * matrix.a, timeline._bounds.y * matrix.d);
		}

		return result;
	}

	override function destroy():Void
	{
		for (tween in symbolTweens)
			tween.cancel();
		symbolTweens.clear();
		super.destroy();
		#if !flash
		_renderTexture = FlxDestroyUtil.destroy(_renderTexture);
		#end
		#if !flash
		unbake();
		#end
		anim = FlxDestroyUtil.destroy(anim);
		for (point in trackedSymbols)
			point.put();
		trackedSymbols.clear();
		library = null;
		timeline = null;
		stageBg = FlxDestroyUtil.destroy(stageBg);
		skew = FlxDestroyUtil.put(skew);
	}
}
