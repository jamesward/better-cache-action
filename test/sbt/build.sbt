name := "better-cache-action-sbt-test"
scalaVersion := "3.10.1"
scalacOptions ++= Seq("-language:strictEquality", "-deprecation", "-Werror")
libraryDependencies += "com.lihaoyi" %% "upickle" % "4.4.3"
libraryDependencies += "com.lihaoyi" %% "os-lib" % "0.11.6"
