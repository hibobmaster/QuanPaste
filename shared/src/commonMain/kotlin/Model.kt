package qp
enum class ImageFormat(val ext:String){ PNG("png"), JPEG("jpg"), WEBP("webp") }
enum class WebPMode { LOSSLESS, LOSSY }
data class ImageExportOptions(val format:ImageFormat=ImageFormat.PNG,val quality:Int=90,val webpMode:WebPMode=WebPMode.LOSSLESS,val preserveAlpha:Boolean=true){
    init { require(quality in 1..100) }
}
fun hotkeys(input:String, expectedCount:Int=5):List<String> = input.uppercase().split(",").map {
    val parts = it.trim().split("+")
    val key = parts.last()
    val mods = parts.dropLast(1)
    val ordered = listOf("CTRL","OPT","SHIFT","CMD").filter { m -> m in mods }
    require(ordered.size == mods.size)
    when {
        mods.isEmpty() && key.matches(Regex("[A-Z]|OFF")) -> key
        key.matches(Regex("F([1-9]|1[012])")) ||
            key.matches(Regex("[A-Z0-9]")) && mods.any { m -> m != "SHIFT" } ->
            (ordered + key).joinToString("+").replace(Regex("^OPT\\+([A-Z])$"), "$1")
        else -> error("Invalid shortcut")
    }
}.also {
    require(expectedCount > 0 && it.size == expectedCount && it.filterNot { k -> k=="OFF" }.groupingBy { k -> k }.eachCount().values.all { n -> n==1 })
}
enum class CaptureAction { COPY, PIN, SAVE }

object Rules {
    fun shortcutList(text: String, count: Int): String? =
        runCatching { hotkeys(text, count).joinToString(",") }.getOrNull()
    fun keys(text: String): String? = runCatching { hotkeys(text).joinToString(",") }.getOrNull()
    fun coordinate(position: Double, scale: Double, bound: Double) =
        kotlin.math.floor(position * scale + 0.5).coerceIn(0.0, bound.coerceAtLeast(0.0))
    fun retained(count: Int, limit: Int) = minOf(count, limit).coerceAtLeast(0)
    fun options(format: String, quality: Int, lossy: Boolean): ImageExportOptions {
        val type = ImageFormat.entries.find { it.name == format } ?: ImageFormat.PNG
        return ImageExportOptions(type, quality.takeIf { it in 1..100 } ?: 90,
            if (lossy) WebPMode.LOSSY else WebPMode.LOSSLESS, type != ImageFormat.JPEG)
    }
    fun color(rgb: Int, mode: Int): String {
        val r = rgb shr 16 and 255
        val g = rgb shr 8 and 255
        val b = rgb and 255
        if (mode == 0) return "#" + (rgb and 0xffffff).toString(16).uppercase().padStart(6, '0')
        if (mode == 1) return "rgb($r, $g, $b)"
        val hi = maxOf(r,g,b)
        val lo = minOf(r,g,b)
        val delta = (hi-lo).toDouble()
        val hue = when {
            hi == lo -> 0.0
            hi == r -> (g-b)/delta
            hi == g -> (b-r)/delta+2
            else -> (r-g)/delta+4
        }
        val sat = if (hi == lo) 0.0 else delta/(255-kotlin.math.abs(hi+lo-255))
        return "hsl(${((hue+6)*60+0.5).toInt()%360}, ${(sat*100+0.5).toInt()}%, ${((hi+lo)/5.1+0.5).toInt()}%)"
    }
}
