# Kotlin Android plugin marker verification

The Android CI build rejected the Kotlin Android 1.9.24 plugin marker POM fetched
from the Gradle Plugin Portal. The existing verification metadata pinned the Maven
Central representation of that marker. Both official sources were fetched directly
over HTTPS on 2026-12-11 and compared before adding an alternate checksum.

| Source | SHA-256 |
| --- | --- |
| [Maven Central](https://repo.maven.apache.org/maven2/org/jetbrains/kotlin/android/org.jetbrains.kotlin.android.gradle.plugin/1.9.24/org.jetbrains.kotlin.android.gradle.plugin-1.9.24.pom) | `c3c2b90e07990d0a92807c1b5b7326b98d26f17a20462b98931a0dba35300ccb` |
| [Gradle Plugin Portal](https://plugins.gradle.org/m2/org/jetbrains/kotlin/android/org.jetbrains.kotlin.android.gradle.plugin/1.9.24/org.jetbrains.kotlin.android.gradle.plugin-1.9.24.pom) | `5109600f9e7177782772b8754de4827e90502aaa6444030a75b9f7dc4ca8a2ef` |

XML parsing confirms identical project coordinates
`org.jetbrains.kotlin.android:org.jetbrains.kotlin.android.gradle.plugin:1.9.24`,
POM packaging, and a single identical dependency:
`org.jetbrains.kotlin:kotlin-gradle-plugin:1.9.24`. Central additionally includes
name, description, website, license, developer and SCM metadata. The Portal marker
omits these descriptive elements and uses different formatting and schema-location
text. Neither representation changes dependency resolution.

The metadata retains the existing checksum and adds only the verified Portal hash
using Gradle's `also-trust` element. Strict dependency verification and metadata
verification remain enabled. No dependency version, repository ordering, binary
checksum or other plugin marker was changed. Local XML checks establish metadata
well-formedness and marker equivalence; the final Android build and unit-test CI
results establish whether dependency resolution and compilation pass.
