package animate.internal;

#if !flash
typedef AnimateRenderer = openfl.display.Context3DRenderer;

class AnimateRendererTools
{
	public static inline function isOpenGL(context:openfl.display3D.Context3D):Bool
	{
		return context.isOpenGL;
	}
}
#end
