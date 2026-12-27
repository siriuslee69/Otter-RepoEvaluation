## ============================================================
## | Otter Code Statistics Root                               |
## | -> Public exports for measuring one repository           |
## ============================================================
##
##   import otter_repo_evaluation
##   var s: ProjectStats = analyzeProject(".")
##   for line in summaryLines(s):
##     echo line

import ./code_stats/types
import ./code_stats/embedded
import ./code_stats/families
import ./code_stats/kinds
import ./code_stats/mirrors
import ./code_stats/answer_shapes
import ./code_stats/empty_ok
import ./code_stats/stamps
import ./code_stats/word_kin
import ./code_stats/kinds_across
import ./code_stats/name_words
import ./code_stats/type_decls
import ./code_stats/shape
import ./code_stats/layout
import ./code_stats/blast
import ./code_stats/state_writes
import ./code_stats/yields
import ./code_stats/diff_review
import ./code_stats/checks
import ./code_stats/conventions
import ./code_stats/ui_depth
import ./code_stats/continuity_types
import ./code_stats/continuity
import ./code_stats/big_regions
import ./code_stats/similar_types
import ./code_stats/similar
import ./code_stats/nesting
import ./code_stats/test_scan
import ./code_stats/pipeline
import ./code_stats/inventory
import ./code_stats/input_scan
import ./code_stats/imports
import ./code_stats/source_metrics
import ./code_stats/project
import ./code_stats/json_out

export types
export embedded
export families
export kinds
export mirrors
export answer_shapes
export stamps
export empty_ok
export word_kin
export kinds_across
export name_words
export type_decls
export shape
export layout
export blast
export state_writes
export yields
export diff_review
export checks
export conventions
export ui_depth
export continuity_types
export continuity
export big_regions
export similar_types
export similar
export nesting
export test_scan
export pipeline
export inventory
export input_scan
export imports
export source_metrics
export project
export json_out
