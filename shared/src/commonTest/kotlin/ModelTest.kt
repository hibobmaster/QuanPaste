import kotlin.test.*
import qp.*
class ModelTest {
    @Test fun shortcuts(){
        assertEquals("A",hotkeys("a,s,h,c,r").first())
        assertFails{hotkeys("A,A,H,C,R")}
        assertEquals("F3",hotkeys("F1,F3,H,C,R")[1])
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
