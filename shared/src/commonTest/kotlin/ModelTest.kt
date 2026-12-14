import kotlin.test.*
import qp.*
class ModelTest {
    @Test fun shortcuts(){
        assertEquals("A",hotkeys("a,s,h,c,r").first())
        assertFails{hotkeys("A,A,H,C,R")}
        assertEquals("F3",hotkeys("F1,F3,H,C,R")[1])
        assertEquals("CTRL+SHIFT+CMD+2",hotkeys("CMD+SHIFT+CTRL+2,OFF,OFF,F12,OPT+F2").first())
        assertFails{hotkeys("A,OPT+A,H,C,R")}
        assertFails{hotkeys("SHIFT+3,S,H,C,R")}
        assertFails{hotkeys("F13,S,H,C,R")}
    }
    @Test fun extensibleShortcuts() {
        assertEquals("A,S,H,C,R,F5,OFF", Rules.shortcutList("a,s,h,c,r,F5,OFF",7))
        assertNull(Rules.shortcutList("a,s,h,c,r,F5,OPT+A",7))
        assertNull(Rules.shortcutList("a,s,h,c,r",7))
    }
    @Test fun quality(){assertFails{ImageExportOptions(quality=101)}}
}
class RulesTest {
    @Test fun nativeRules(){
        assertEquals(13.0, Rules.coordinate(6.5,2.0,100.0))
        assertEquals(10.0, Rules.coordinate(12.0,2.0,10.0))
        assertEquals("hsl(0, 100%, 50%)",Rules.color(0xff0000,2))
        assertEquals("#0000FF",Rules.color(255,0))
        assertFalse(Rules.options("JPEG",90,false).preserveAlpha)
        assertEquals(100,Rules.retained(105,100))
        assertNull(Rules.keys("bad"))
    }
}
