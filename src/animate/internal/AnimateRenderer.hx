package animate.internal;

#if !flash
#if lime_bgfx
typedef AnimateRenderer = openfl.display.Context3DRenderer;
#else
typedef AnimateRenderer = openfl.display.OpenGLRenderer;
#end

class AnimateRendererTools
{
	public static inline function isOpenGL(context:openfl.display3D.Context3D):Bool
	{
		#if lime_bgfx
		return context.isOpenGL;
		#else
		return true;
		#end
	}
}
#end
