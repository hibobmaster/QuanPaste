plugins { kotlin("multiplatform") }
kotlin {
 macosArm64 { binaries.framework { baseName = "QuanPasteCore"; isStatic = true; binaryOption("smallBinary","true") } }
 sourceSets.commonTest.dependencies { implementation(kotlin("test")) }
}
