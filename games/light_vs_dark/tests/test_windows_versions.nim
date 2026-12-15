## Windows package numbers never change the gameplay or network identity.
import ../versions

block releaseNumbers:
  let tags = "lvd-v152\nlvd-v151.15\nlvd-v1520.3\nlvd-v152.2-rc1\nlvd-v152.3.4"
  doAssert nextWindowsBuild(152, tags) == 1
  doAssert nextWindowsBuild(152, tags & "\nlvd-v152.1") == 2
  doAssert nextWindowsBuild(152, "lvd-v152.10\r\nlvd-v152.9\r\n") == 11
  doAssert nextWindowsBuild(153, "lvd-v152.10") == 1

block localNumbers:
  doAssert nextWindowsBuild(152, "", previous = 1) == 2
  doAssert nextWindowsBuild(152, "lvd-v152.7", previous = 2) == 8
  doAssert nextWindowsBuild(152, "lvd-v152.7", previous = 9) == 10

block labels:
  doAssert versionLabel(152, 0) == "v152"
  doAssert versionLabel(152, 1) == "v152.1"
  doAssert versionLabel(152, 10) == "v152.10"
