package animate.internal.filters;

import openfl.display.BitmapData;
import openfl.filters.BlurFilter;
import openfl.geom.Point;

#if lime
class StackBlur
{
	public static function applyFilter(bitmap:BitmapData, filter:BlurFilter, point:Point)
	{
		#if (web && html5)
		@:privateAccess
		lime._internal.graphics.ImageDataUtil.gaussianBlur(bitmap.image, bitmap.image, bitmap.rect.__toLimeRectangle(), point.__toLimeVector2(), filter.blurX,
			filter.blurY, filter.quality);
		#else
		blur(bitmap, filter.blurX, filter.blurY, filter.quality);
		#end
	}

	public static function blur(bitmap:BitmapData, blurX:Float, blurY:Float, quality:Int):Void
	{
		final image = bitmap.image;
		@:privateAccess
		if (image == null || !lime._internal.graphics.StackBlur.canBlur(image, blurX, blurY))
			return;
		@:privateAccess
		lime._internal.graphics.StackBlur.blurPixels(image, blurX, blurY, quality);
		image.dirty = true;
		image.version++;
	}
}
#else
typedef StackBlur = Dynamic;
#end
