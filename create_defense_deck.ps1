$ErrorActionPreference = "Stop"

$out = Join-Path (Get-Location) "Cross_Sign_Language_Translator_Defense.pptx"
if (Test-Path $out) {
  $stamp = Get-Date -Format "yyyyMMdd_HHmmss"
  $out = Join-Path (Get-Location) "Cross_Sign_Language_Translator_Defense_$stamp.pptx"
}

function C($hex) {
  $r = [Convert]::ToInt32($hex.Substring(0,2),16)
  $g = [Convert]::ToInt32($hex.Substring(2,2),16)
  $b = [Convert]::ToInt32($hex.Substring(4,2),16)
  return $r + ($g * 256) + ($b * 65536)
}

$Blue = C "0B3C5D"; $Accent = C "1F77B4"; $Light = C "EAF2F8"
$Mid = C "D8EAF7"; $Text = C "1F2937"; $Muted = C "6B7280"
$Grid = C "B8C7D9"; $White = C "FFFFFF"; $Red = C "B91C1C"
$Green = C "15803D"; $Orange = C "B45309"; $Purple = C "7C3AED"

$ppt = New-Object -ComObject PowerPoint.Application
$ppt.Visible = 1
$pres = $ppt.Presentations.Add()
$pres.PageSetup.SlideWidth = 960
$pres.PageSetup.SlideHeight = 540
$script:SlideNo = 0

function Set-Font($range, $size, $color, $bold=$false, $align=1) {
  $range.Font.Name = "Aptos"
  $range.Font.Size = [single]$size
  $range.Font.Color.RGB = [int]$color
  $range.Font.Bold = $(if ($bold) { -1 } else { 0 })
  $range.ParagraphFormat.Alignment = $align
}

function Add-Text($sl, $x, $y, $w, $h, $text, $size=14, $color=$Text, $bold=$false, $align=1) {
  $sh = $sl.Shapes.AddTextbox(1, $x, $y, $w, $h)
  $sh.TextFrame.MarginLeft = 4; $sh.TextFrame.MarginRight = 4
  $sh.TextFrame.MarginTop = 2; $sh.TextFrame.MarginBottom = 2
  $sh.TextFrame.WordWrap = -1
  $tr = $sh.TextFrame.TextRange
  $tr.Text = $text
  Set-Font $tr $size $color $bold $align
  return $sh
}

function Add-Box($sl, $x, $y, $w, $h, $text="", $fill=$White, $line=$Grid, $size=13, $color=$Text, $bold=$false, $align=1) {
  $sh = $sl.Shapes.AddShape(1, $x, $y, $w, $h)
  $sh.Fill.ForeColor.RGB = $fill
  if ($line -eq $null) { $sh.Line.Visible = 0 } else { $sh.Line.Visible = -1; $sh.Line.ForeColor.RGB = $line }
  if ($text -ne "") {
    $sh.TextFrame.MarginLeft = 8; $sh.TextFrame.MarginRight = 8
    $sh.TextFrame.MarginTop = 5; $sh.TextFrame.MarginBottom = 5
    $sh.TextFrame.WordWrap = -1
    $tr = $sh.TextFrame.TextRange
    $tr.Text = $text
    Set-Font $tr $size $color $bold $align
  }
  return $sh
}

function Add-Placeholder($sl, $x, $y, $w, $h, $title, $sub="Insert figure/screenshot here") {
  $sh = Add-Box $sl $x $y $w $h "$title`n$sub" (C "F7FAFC") $Grid 14 $Blue $true 2
  try { $sh.Line.DashStyle = 4 } catch {}
  return $sh
}

function Add-Metric($sl, $x, $y, $w, $h, $value, $label, $color=$Accent, $note="") {
  $sh = Add-Box $sl $x $y $w $h "" $White $Grid
  Add-Text $sl ($x+4) ($y+12) ($w-8) 32 $value 24 $color $true 2 | Out-Null
  Add-Text $sl ($x+4) ($y+48) ($w-8) 20 $label 10 $Text $true 2 | Out-Null
  if ($note -ne "") { Add-Text $sl ($x+4) ($y+70) ($w-8) 18 $note 8 $Muted $false 2 | Out-Null }
  return $sh
}

function Add-Base($title, $section="") {
  $script:SlideNo++
  $sl = $pres.Slides.Add($script:SlideNo, 12)
  Add-Box $sl 0 0 960 12 "" $Blue $null | Out-Null
  Add-Text $sl 40 24 780 34 $title 22 $Blue $true | Out-Null
  Add-Box $sl 40 64 880 1.5 "" $Accent $null | Out-Null
  Add-Text $sl 40 514 680 16 "Cross-Sign-Language Translator for Deaf Signers | Thesis Defense" 7 $Muted | Out-Null
  Add-Text $sl 884 510 42 18 "$script:SlideNo" 8 $Muted $false 3 | Out-Null
  if ($section -ne "") { Add-Text $sl 805 27 115 20 $section 8 $Accent $true 3 | Out-Null }
  return $sl
}

function Set-Notes($sl, $note) {
  try {
    $sl.NotesPage.Shapes.Placeholders(2).TextFrame.TextRange.Text = $note
  } catch {
    $n = $sl.NotesPage.Shapes.AddTextbox(1, 50, 300, 600, 300)
    $n.TextFrame.TextRange.Text = $note
  }
}

function Add-Table($sl, $x, $y, $w, $h, $headers, $rows, $fracs) {
  $rowH = $h / ($rows.Count + 1)
  $cx = $x
  for ($i=0; $i -lt $headers.Count; $i++) {
    $cw = $w * $fracs[$i]
    Add-Box $sl $cx $y $cw $rowH $headers[$i] $Blue $White 9 $White $true 2 | Out-Null
    $cx += $cw
  }
  for ($r=0; $r -lt $rows.Count; $r++) {
    $cx = $x
    $fill = $(if ($r % 2 -eq 0) { C "F7FAFC" } else { $White })
    for ($c=0; $c -lt $headers.Count; $c++) {
      $cw = $w * $fracs[$c]
      $align = $(if ($c -eq 0) { 1 } else { 2 })
      Add-Box $sl $cx ($y + ($r+1)*$rowH) $cw $rowH $rows[$r][$c] $fill $Grid 8.5 $Text $false $align | Out-Null
      $cx += $cw
    }
  }
}

function Add-Bar($sl, $x, $y, $w, $label, $value, $color, $scale=100, $suffix="%") {
  Add-Text $sl $x $y 90 18 $label 9 $Text $true 3 | Out-Null
  Add-Box $sl ($x+105) ($y+5) $w 9 "" (C "E5E7EB") $null | Out-Null
  Add-Box $sl ($x+105) ($y+5) ($w * [Math]::Min($value/$scale,1)) 9 "" $color $null | Out-Null
  $v = if ($suffix -eq "") { "{0:0.0}" -f $value } else { "{0:0.0}{1}" -f $value,$suffix }
  Add-Text $sl ($x+112+$w) $y 58 18 $v 8.5 $Text $true | Out-Null
}

# 1
$script:SlideNo++
$sl = $pres.Slides.Add($script:SlideNo, 12)
Add-Box $sl 0 0 288 540 "" $Blue $null | Out-Null
Add-Box $sl 288 0 10 540 "" $Accent $null | Out-Null
Add-Text $sl 40 54 210 30 "THESIS DEFENSE" 13 $White $true | Out-Null
Add-Text $sl 330 78 570 110 "Cross-Sign-Language Translator for Deaf Signers Using Machine Learning and Animation" 28 $Blue $true | Out-Null
Add-Text $sl 335 220 500 55 "Marc Aldwin L. Flores`nBachelor of Science in Computer Science" 15 $Text $true | Out-Null
Add-Text $sl 335 420 500 24 "University of Southern Mindanao" 11 $Muted | Out-Null
Add-Placeholder $sl 42 145 205 145 "Insert seal or project image" "Optional thesis/logo figure" | Out-Null
Set-Notes $sl "Good day. I am Marc Aldwin L. Flores, and I will present my thesis entitled Cross-Sign-Language Translator for Deaf Signers Using Machine Learning and Animation. This defense focuses on the system results, findings, limitations, and recommended future work."

# 2
$sl = Add-Base "Problem and Study Objective" "Overview"
Add-Box $sl 55 95 410 160 "Problem`n- ASL and FSL are distinct sign languages.`n- Direct word-level mapping is limited.`n- Live recognition varies with signer and camera input." $White $Grid 14 $Text $false | Out-Null
Add-Box $sl 495 95 410 160 "Objective`n- Build an ASL-FSL isolated-sign translator.`n- Use keypoint sequences and Bi-LSTM models.`n- Deploy a mobile prototype with animation support." $Light $Grid 14 $Text $false | Out-Null
Add-Box $sl 80 315 800 82 "Defense focus`nControlled offline performance was achieved, but live mobile use still has limitations." (C "F7FAFC") $Grid 17 $Blue $true 2 | Out-Null
Set-Notes $sl "The core problem is that ASL and FSL are different sign languages, so direct communication between signers is not automatic. The objective was to build a prototype that recognizes isolated signs in one language and displays the equivalent word in the other. I will present this as a controlled academic prototype, not a production-ready translator."

# 3
$sl = Add-Base "System Overview / Pipeline" "Overview"
$steps = @(
  @("Video capture","Phone or recorded clips"), @("MediaPipe","Pose + hand keypoints"),
  @("Preprocess","Normalize, smooth, 64 frames"), @("Bi-LSTM","ASL or FSL model"),
  @("Translate","Equivalent gloss + animation")
)
for ($i=0; $i -lt $steps.Count; $i++) {
  $x = 45 + $i*176
  Add-Box $sl $x 126 132 90 "$($steps[$i][0])`n$($steps[$i][1])" $(if($i%2 -eq 0){$White}else{$Light}) $Grid 11 $Blue $true 2 | Out-Null
  if ($i -lt 4) { Add-Text $sl ($x+136) 152 35 25 ">" 19 $Accent $true 2 | Out-Null }
}
Add-Placeholder $sl 90 300 345 110 "Insert system architecture figure" "Pipeline or conceptual framework" | Out-Null
Add-Placeholder $sl 525 300 345 110 "Insert sample animation output" "Skeleton/avatar result" | Out-Null
Set-Notes $sl "The system starts with a video or live phone capture. MediaPipe extracts upper-body pose and hand landmarks. The sequence is normalized, smoothed, and converted into a fixed 64-frame input with 258 features per frame. A Bi-LSTM classifier predicts the source sign, then the application maps it to the target language equivalent and displays the output."

# 4
$sl = Add-Base "Dataset Summary" "Data"
Add-Table $sl 60 95 365 330 @("Item","Value") @(
  @("Sign languages","ASL and FSL"), @("Vocabulary","35 shared signs"), @("Signers","6 per language"),
  @("Repetitions","20 per sign"), @("Raw clips","4,200 per language"), @("Model input","64 x 258")
) @(0.45,0.55)
Add-Box $sl 485 110 410 82 "Dataset design`nBalanced controlled recordings for comparable ASL and FSL experiments." $Light $Grid 13 $Text $false | Out-Null
Add-Placeholder $sl 485 225 410 165 "Insert dataset distribution graph" "ASL and FSL clips per sign" | Out-Null
Set-Notes $sl "The study used two locally recorded datasets, one for ASL and one for FSL. Each language had 35 isolated signs, 6 signers, and 20 repetitions per sign. After preprocessing, the model input was standardized to 64 frames by 258 keypoint features. This balance makes the two models easier to compare, but the number of unique signers remains limited."

# 5
$sl = Add-Base "Data Preprocessing" "Data"
$items = @(
  @("MediaPipe keypoints","132 pose + 63 left hand + 63 right hand"),
  @("Normalization","Reduce body-size and camera-distance effects"),
  @("Smoothing","Window size 3 to reduce jitter"),
  @("Sequence length","Pad or trim to 64 frames"),
  @("Augmentation","Noise, time shift, speed variation")
)
for ($i=0; $i -lt $items.Count; $i++) {
  Add-Box $sl 65 (98+$i*60) 390 43 "$($items[$i][0])`n$($items[$i][1])" $(if($i%2 -eq 0){$White}else{C "F7FAFC"}) $Grid 10.5 $Text $false | Out-Null
}
Add-Placeholder $sl 515 95 350 125 "Insert keypoint extraction figure" "MediaPipe visualization" | Out-Null
Add-Table $sl 515 265 350 140 @("Augmentation","Value") @(
  @("Gaussian noise","std = 0.005"), @("Time shifting","-3 to +3 frames"),
  @("Speed variation","90% frame sampling"), @("Training size","2,100 to 12,600 clips")
) @(0.58,0.42)
Set-Notes $sl "The raw recordings were converted into keypoint sequences using MediaPipe. Only pose and hand landmarks were used for the model input, giving 258 features per frame. Normalization reduced differences caused by body size and camera distance. Smoothing reduced jitter, and all clips were padded or trimmed to 64 frames. Augmentation was applied only to the training set."

# 6
$sl = Add-Base "Model Training Setup" "Training"
Add-Table $sl 60 95 410 335 @("Parameter","Setup") @(
  @("Architecture","Bi-LSTM"), @("Layers","2 bidirectional LSTM layers"), @("Units","128 LSTM, 128 dense"),
  @("Dropout","0.3"), @("Optimizer / loss","Adam / categorical cross-entropy"), @("Split","Signer-held-out"),
  @("Early stopping","Patience 40, best weights restored")
) @(0.42,0.58)
Add-Box $sl 520 105 350 80 "Signer-held-out split`nTrain: P01, P02, P04 | Validation: P05 | Test: P06" $Light $Grid 12.5 $Blue $true 2 | Out-Null
Add-Placeholder $sl 520 225 350 170 "Insert training history graph" "Accuracy/loss curves" | Out-Null
Set-Notes $sl "Both ASL and FSL models used the same Bi-LSTM configuration so that their results could be compared fairly. The split was signer-held-out: the validation and test signers were separate from the training signers. This was important because the model needed to be evaluated on unseen signers, not only new repetitions from the same people."

# 7
$sl = Add-Base "Overfitting Mitigation Measures" "Training"
Add-Table $sl 55 100 850 260 @("Measure","Implementation","Purpose") @(
  @("Dropout","0.3","Reduce memorization"), @("Augmentation","Noise, shift, speed","Increase variation"),
  @("Early stopping","Best validation checkpoint","Avoid late-epoch degradation"),
  @("Signer-held-out split","Separate test signer","Measure generalization"),
  @("Confusion analysis","Per-class inspection","Identify weak signs")
) @(0.25,0.35,0.40)
Add-Box $sl 90 395 780 58 "Important interpretation`nThese measures reduced risk, but limited signer diversity still means possible overfitting remains." (C "FEF2F2") (C "FCA5A5") 13 $Text $true 2 | Out-Null
Set-Notes $sl "Several steps were applied to reduce overfitting: dropout, training-only augmentation, early stopping, a signer-held-out split, and confusion matrix inspection. However, these do not fully remove the risk. Because the dataset still had a small number of unique signers, the model may have learned some signer-specific movement patterns."

# 8
$sl = Add-Base "ASL Model Results" "Results"
Add-Metric $sl 60 95 195 92 "82.9%" "Test accuracy" $Accent "580 / 700 correct" | Out-Null
Add-Metric $sl 275 95 195 92 "0.801" "Macro F1" $Blue "35 signs" | Out-Null
Add-Metric $sl 490 95 195 92 "19" "Signs at 100%" $Green "out of 35" | Out-Null
Add-Metric $sl 705 95 195 92 "8" "Below 80%" $Orange "needs review" | Out-Null
Add-Bar $sl 90 245 305 "Accuracy" 82.9 $Accent
Add-Bar $sl 90 295 305 "Macro F1" 80.1 $Blue
Add-Placeholder $sl 510 230 350 150 "Insert ASL result graph" "Per-word accuracy or F1" | Out-Null
Set-Notes $sl "For the ASL model, the held-out test accuracy was 82.9 percent, with a macro F1 score of 0.801. Nineteen signs reached perfect recognition on the test signer, but eight signs were below 80 percent. This means the model performed well overall in the controlled test setting, but performance was uneven across signs."

# 9
$sl = Add-Base "FSL Model Results" "Results"
Add-Metric $sl 60 95 195 92 "88.0%" "Test accuracy" $Accent "616 / 700 correct" | Out-Null
Add-Metric $sl 275 95 195 92 "0.866" "Macro F1" $Blue "35 signs" | Out-Null
Add-Metric $sl 490 95 195 92 "22" "Signs at 100%" $Green "out of 35" | Out-Null
Add-Metric $sl 705 95 195 92 "4" "Below 80%" $Orange "fewer weak signs" | Out-Null
Add-Bar $sl 90 245 305 "Accuracy" 88.0 $Accent
Add-Bar $sl 90 295 305 "Macro F1" 86.6 $Blue
Add-Placeholder $sl 510 230 350 150 "Insert FSL result graph" "Per-word accuracy or F1" | Out-Null
Set-Notes $sl "For the FSL model, the held-out test accuracy was 88.0 percent, and the macro F1 score was 0.866. Compared with ASL, it had more signs at 100 percent accuracy and fewer low-performing signs. This suggests that, in the collected dataset, several FSL signs were more separable using the selected keypoint representation."

# 10
$sl = Add-Base "Comparative Analysis: ASL vs FSL" "Results"
Add-Table $sl 60 85 530 350 @("Metric","ASL","FSL") @(
  @("Test accuracy","82.9%","88.0%"), @("Test loss","1.2950","0.8633"), @("Macro F1","0.801","0.866"),
  @("Signs at 100%","19","22"), @("Signs below 80%","8","4"), @("Signs at 0%","1","0"),
  @("Best validation accuracy","87.57%","84.58%")
) @(0.46,0.27,0.27)
Add-Bar $sl 630 130 185 "ASL" 82.9 $Blue
Add-Bar $sl 630 185 185 "FSL" 88.0 $Accent
Add-Box $sl 620 305 275 80 "Finding`nFSL performed better overall, but both models still had sign-specific errors." $Light $Grid 12 $Text $true 2 | Out-Null
Set-Notes $sl "The comparative results show that the FSL model performed better overall: higher accuracy, lower loss, higher macro F1, and fewer low-accuracy signs. Since both models used the same architecture and preprocessing, the difference is likely related to the motion patterns in the collected signs and how distinguishable they were using pose and hand keypoints."

# 11
$sl = Add-Base "Confusion Matrix / Low-Accuracy Signs" "Results"
Add-Placeholder $sl 55 95 425 260 "Insert confusion matrix" "ASL and/or FSL confusion matrix" | Out-Null
Add-Table $sl 510 95 380 230 @("ASL sign","Acc.","Confused with","Count") @(
  @("HOUSE","0.00%","HURRY","6"), @("ALWAYS","10.00%","WHERE","18"),
  @("SCHOOL","15.00%","FRIEND","7"), @("DRINK","35.00%","EAT","13"),
  @("EAT","40.00%","THANKYOU","12")
) @(0.28,0.18,0.34,0.20)
Add-Box $sl 510 360 380 58 "FSL low-accuracy signs`nSISTER 15%, WHAT 15%, HANDSOME 25%, GRANDMOTHER 30%" (C "F7FAFC") $Grid 10.5 $Text $true 2 | Out-Null
Set-Notes $sl "The confusion matrix shows where the models made repeated classification errors. In ASL, the most problematic signs included HOUSE, ALWAYS, SCHOOL, DRINK, and EAT. In FSL, fewer signs were weak, but SISTER, WHAT, HANDSOME, and GRANDMOTHER still showed low accuracy. The common pattern is visual or temporal similarity between signs."

# 12
$sl = Add-Base "Motion Similarity Analysis" "Results"
Add-Box $sl 70 105 350 75 "ALWAYS vs WHERE`nMost frequent ASL confusion pair" $Light $Grid 15 $Blue $true 2 | Out-Null
Add-Metric $sl 80 225 160 90 "0.1468" "First 60% distance" $Accent "more similar" | Out-Null
Add-Metric $sl 260 225 160 90 "0.2496" "Last 40% distance" $Blue "more separated" | Out-Null
Add-Placeholder $sl 500 95 385 260 "Insert trajectory comparison" "Right-wrist distance graph" | Out-Null
Add-Box $sl 85 395 790 52 "Interpretation: early motion overlap likely contributed to ALWAYS being predicted as WHERE." (C "F7FAFC") $Grid 13 $Text $true 2 | Out-Null
Set-Notes $sl "To explain the ALWAYS and WHERE confusion, the study compared the right-wrist trajectory. The first 60 percent of the sequence had a lower distance of 0.1468, meaning the movements were more similar early in the sign. The last 40 percent had a higher distance of 0.2496, showing more separation later. This supports the confusion matrix result."

# 13
$sl = Add-Base "Offline Evaluation vs Live Mobile Recognition" "Mobile"
Add-Box $sl 60 105 400 255 "Offline evaluation`nPrepared and cleaned clips`nFixed preprocessing pipeline`nHeld-out signer test set`nUseful for controlled model comparison" $White $Grid 14 $Text $false 2 | Out-Null
Add-Box $sl 500 105 400 255 "Live mobile recognition`nPhone camera framing varies`nLighting and hand detection vary`nSigning speed changes input quality`nNeeds separate live validation" $Light $Grid 14 $Text $false 2 | Out-Null
Add-Box $sl 90 395 780 55 "Main point: high offline accuracy does not automatically guarantee reliable live phone recognition." (C "FEF2F2") (C "FCA5A5") 13.5 $Red $true 2 | Out-Null
Set-Notes $sl "Offline evaluation and live mobile recognition are not the same condition. The offline clips were already recorded and processed consistently. Live phone recognition adds variation from camera framing, lighting, hand detection quality, signer speed, and user positioning. This is why the thesis treats mobile recognition as a prototype verification stage rather than proof of production readiness."

# 14
$sl = Add-Base "Keras vs TFLite Verification" "Mobile"
Add-Table $sl 40 110 880 190 @("Input","TFLite","Conf.","Keras","Conf.","Result") @(
  @("LOVE","LOVE","100.00%","LOVE","100.00%","Match"),
  @("HAPPY","HAPPY","98.18%","HAPPY","98.18%","Match"),
  @("GOODMORNING","GOODMORNING","99.99%","GOODMORNING","99.99%","Match")
) @(0.20,0.18,0.14,0.18,0.14,0.16)
Add-Box $sl 85 355 790 70 "Interpretation`nThe conversion and mobile integration matched Keras for the tested live inputs; errors are more likely from live input variation or model generalization." $Light $Grid 12 $Text $true 2 | Out-Null
Set-Notes $sl "This verification checked whether TensorFlow Lite conversion or mobile integration changed the model output. The same exported live mobile inputs were tested in both TFLite and the original Keras model. LOVE, HAPPY, and GOODMORNING all matched with the same confidence values. This does not prove the system is always correct; it only shows that the conversion itself was consistent for these tests."

# 15
$sl = Add-Base "Mobile Prototype Screenshots" "Mobile"
Add-Placeholder $sl 55 95 265 330 "Capture screen" "Insert phone screenshot" | Out-Null
Add-Placeholder $sl 348 95 265 330 "Result screen" "Insert phone screenshot" | Out-Null
Add-Placeholder $sl 641 95 265 330 "Settings screen" "Insert phone screenshot" | Out-Null
Set-Notes $sl "The mobile prototype was developed in Flutter and integrated with TensorFlow Lite. The main capture screen is used to record the sign and select the translation direction. The result screen displays the predicted gloss, confidence, translated equivalent, and alternatives when enabled. The settings screen controls prototype options such as overlays and recognition direction."

# 16
$sl = Add-Base "Usability Evaluation Results" "Evaluation"
Add-Metric $sl 60 95 195 90 "3.97" "Overall mean" $Accent "High" | Out-Null
Add-Metric $sl 275 95 195 90 "4.58" "Willingness to use" $Green "Excellent" | Out-Null
Add-Metric $sl 490 95 195 90 "3.60" "Translation comprehension" $Orange "High, but lowest" | Out-Null
Add-Metric $sl 705 95 195 90 "20" "Participants" $Blue "25 items" | Out-Null
Add-Bar $sl 95 235 600 "Ease" 4.04 $Blue 5 ""
Add-Bar $sl 95 275 600 "Display" 3.97 $Accent 5 ""
Add-Bar $sl 95 315 600 "Comprehension" 3.60 $Orange 5 ""
Add-Bar $sl 95 355 600 "Speed" 3.64 $Purple 5 ""
Add-Bar $sl 95 395 600 "Willingness" 4.58 $Green 5 ""
Add-Box $sl 95 450 770 32 "Lowest area: translation comprehension, consistent with confusion among visually similar signs." (C "F7FAFC") $Grid 10.5 $Text $true 2 | Out-Null
Set-Notes $sl "The usability evaluation involved 20 participants and 25 questionnaire items. The overall mean was 3.97, interpreted as High. Willingness to use the app was the strongest category at 4.58, interpreted as Excellent. Translation comprehension was still High at 3.60, but it was the lowest category, which aligns with the model's difficulty on visually similar signs."

# 17
$sl = Add-Base "Key Limitations" "Discussion"
$limits = @(
  @("Limited vocabulary","35 isolated signs only"), @("Limited signer diversity","Possible signer-specific learning"),
  @("Similar sign motions","Confusions such as ALWAYS-WHERE"), @("Offline-live gap","Prepared clips differ from phone input"),
  @("Prototype output","Academic system, not production-ready")
)
for ($i=0; $i -lt $limits.Count; $i++) {
  $x = 65 + (($i % 2) * 435)
  $y = 95 + ([Math]::Floor($i / 2) * 100)
  $warn = ($i -in 1,2,3)
  Add-Box $sl $x $y 390 74 "$($limits[$i][0])`n$($limits[$i][1])" $(if($warn){C "FEF2F2"}else{C "F7FAFC"}) $(if($warn){C "FCA5A5"}else{$Grid}) 13 $(if($warn){$Red}else{$Blue}) $true 2 | Out-Null
}
Set-Notes $sl "The main limitations are important to state clearly. The vocabulary was limited to 35 isolated signs and did not support continuous signing or sentence-level grammar. The dataset had limited signer diversity, so possible overfitting remains. Similar motions caused misclassification, and live mobile camera input introduced variation that was not fully captured by offline evaluation."

# 18
$sl = Add-Base "Recommendations" "Discussion"
$recs = @(
  @("More signers","Include body types, ages, speeds, regions, and left-handed signers"),
  @("Live mobile validation","Evaluate phone-captured keypoints separately"),
  @("Richer hand features","Use orientation, handshape, and stronger 3D features"),
  @("Improve animation","Clearer skeleton/avatar or sign demonstrations"),
  @("Larger vocabulary","Expand beyond the current 35 direct word mappings")
)
for ($i=0; $i -lt $recs.Count; $i++) {
  Add-Box $sl 80 (100+$i*62) 800 46 "$($recs[$i][0])`n$($recs[$i][1])" $(if($i%2 -eq 0){$White}else{$Light}) $Grid 11 $Text $false | Out-Null
}
Set-Notes $sl "The recommendations follow directly from the limitations. Future work should collect data from more diverse signers, include a separate live mobile validation phase, add richer hand and motion features, improve the skeleton or avatar visualization, and expand the vocabulary with expert validation of ASL-FSL mappings."

# 19
$sl = Add-Base "Conclusion" "Conclusion"
Add-Box $sl 80 105 800 82 "The prototype demonstrated controlled word-level ASL-FSL recognition and translation." $Light $Grid 18 $Blue $true 2 | Out-Null
Add-Box $sl 105 235 340 100 "What worked`nBi-LSTM models recognized many isolated signs from held-out signers." $White $Grid 13 $Green $true 2 | Out-Null
Add-Box $sl 515 235 340 100 "What remains`nLive recognition needs stronger validation and more diverse training data." $White $Grid 13 $Red $true 2 | Out-Null
Add-Box $sl 90 395 780 58 "Final position: useful academic controlled system, but not yet production-ready." (C "F7FAFC") $Grid 15 $Blue $true 2 | Out-Null
Set-Notes $sl "In conclusion, the study shows that a keypoint-based Bi-LSTM approach can support word-level ASL-FSL recognition under controlled conditions. The mobile prototype also demonstrated on-device inference and translation. However, the system should be presented honestly as an academic controlled prototype. It is not yet production-ready because of limited vocabulary, limited signer diversity, visually similar signs, and the offline-to-live mobile gap."

# 20
$script:SlideNo++
$sl = $pres.Slides.Add($script:SlideNo, 12)
Add-Box $sl 0 0 960 540 "" $Blue $null | Out-Null
Add-Box $sl 0 500 960 40 "" $Accent $null | Out-Null
Add-Text $sl 80 120 800 90 "Thank You" 42 $White $true 2 | Out-Null
Add-Text $sl 120 235 720 55 "Questions and Recommendations" 22 $Mid $true 2 | Out-Null
Add-Text $sl 160 392 640 35 "Cross-Sign-Language Translator for Deaf Signers Using Machine Learning and Animation" 10 $White $false 2 | Out-Null
Set-Notes $sl "Thank the panel and invite questions. If asked about readiness, emphasize that the system works as a controlled academic prototype, while future work is needed before real-world deployment."

$pres.SaveAs($out, 24)
$pres.Close()
$ppt.Quit()
[System.Runtime.InteropServices.Marshal]::ReleaseComObject($pres) | Out-Null
[System.Runtime.InteropServices.Marshal]::ReleaseComObject($ppt) | Out-Null
Write-Output $out
