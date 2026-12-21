import QtQuick
import QtTest
import ".." as Spaces

TestCase {
  name: "PreviewMotion"
  when: windowShown

  Spaces.PreviewMotion {
    id: motion
    entryDuration: 250
    returnDuration: 180
  }
  SignalSpy { id: finished; target: motion; signalName: "finished" }

  function init() {
    motion.reset()
    motion.entryDuration = 250
    motion.returnDuration = 180
    finished.clear()
  }

  function present() {
    motion.present()
    tryCompare(motion, "zooming", false)
    compare(motion.desktopScale, 0.94)
    compare(motion.opacity, 1)
  }

  function test_confirmaConZoomYFundidoFinal() {
    present()
    motion.finish()
    verify(motion.returning)
    tryVerify(() => motion.desktopScale > 0.94 && motion.desktopScale < 0.998)
    compare(motion.opacity, 1)
    compare(finished.count, 0)
    tryCompare(finished, "count", 1)
    compare(motion.desktopScale, 1)
    compare(motion.opacity, 0)
    verify(!motion.zooming)
  }

  function test_confirmaDuranteLaEntrada() {
    motion.present()
    tryVerify(() => motion.desktopScale > 0.95 && motion.desktopScale < 0.99)
    const visibleScale = motion.desktopScale
    motion.finish()
    compare(motion.desktopScale, visibleScale)
    tryCompare(finished, "count", 1)
    compare(motion.desktopScale, 1)
  }

  function test_reabrirConservaLaEscalaYCancelaElCierreAnterior() {
    present()
    motion.finish()
    tryVerify(() => motion.desktopScale > 0.95 && motion.desktopScale < 0.998)
    const visibleScale = motion.desktopScale
    motion.present()
    compare(motion.desktopScale, visibleScale)
    verify(!motion.returning)
    tryCompare(motion, "zooming", false)
    compare(motion.desktopScale, 0.94)
    compare(motion.opacity, 1)
    compare(finished.count, 0)
    motion.finish()
    tryCompare(finished, "count", 1)
  }

  function test_otroAtajoRetiraLaTransicion() {
    present()
    motion.finish()
    tryVerify(() => motion.progress > 0 && motion.progress < 1)
    motion.reset()
    verify(!motion.zooming)
    compare(motion.desktopScale, 1)
    compare(motion.opacity, 1)
    wait(motion.returnDuration + 50)
    compare(finished.count, 0)
  }

  function test_sinAnimaciones() {
    motion.entryDuration = 0
    motion.returnDuration = 0
    motion.present()
    compare(motion.desktopScale, 0.94)
    motion.finish()
    verify(!motion.zooming)
    compare(finished.count, 1)
  }
}
