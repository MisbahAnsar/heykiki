'use client'

import { useEffect, useRef, useState, type RefObject } from 'react'

/**
 * A looping clip of the notch in /island/videos/<name>.{webm,mp4,webp}.
 * The poster is a plain lazy image, so it shows without JavaScript and is all you get with reduced motion.
 * The video loads once the card is near the viewport and plays only while it is on screen.
 */
export function NotchVideoCard({ name, label, width, height, className = '', still, videoRef, onTimeUpdate }: {
  name: string; label: string; width: number; height: number; className?: string
  /** Another picture to show in place of the poster while there is no video (reduced motion). */
  still?: string
  videoRef?: RefObject<HTMLVideoElement | null>
  onTimeUpdate?: (seconds: number) => void
}) {
  const box = useRef<HTMLDivElement>(null)
  const ownVideo = useRef<HTMLVideoElement>(null)
  const video = videoRef ?? ownVideo
  const [motion, setMotion] = useState(false)
  const [near, setNear] = useState(false)
  const [visible, setVisible] = useState(false)
  const src = `/island/videos/${name}`

  useEffect(() => {
    const query = window.matchMedia('(prefers-reduced-motion: reduce)')
    const update = () => setMotion(!query.matches)
    update()
    query.addEventListener('change', update)
    return () => query.removeEventListener('change', update)
  }, [])

  useEffect(() => {
    const el = box.current
    if (!el || !motion) return
    const loader = new IntersectionObserver(([e]) => {
      if (!e.isIntersecting) return
      setNear(true)
      loader.disconnect()
    }, { rootMargin: '300px 0px' })
    // A quarter on screen, so the card peeking in from the side of the phone carousel stays paused.
    const player = new IntersectionObserver(([e]) => setVisible(e.intersectionRatio >= 0.25), { threshold: [0, 0.25] })
    loader.observe(el)
    player.observe(el)
    return () => {
      loader.disconnect()
      player.disconnect()
    }
  }, [motion])

  useEffect(() => {
    const v = video.current
    if (!v) return
    if (!visible) return v.pause()
    v.muted = true // React does not always set the attribute that autoplay rules look for
    v.play().catch(() => {}) // blocked (low power mode): the poster stays
  }, [visible, motion, video])

  return (
    <div ref={box} className={`relative overflow-hidden rounded-[22px] bg-black ${className}`}>
      {/* eslint-disable-next-line @next/next/no-img-element -- already sized and compressed; must match the video frame for frame */}
      <img src={`/island/videos/${still && !motion ? still : name}.webp`} width={width} height={height} alt={label} loading="lazy" decoding="async" className="absolute inset-0 size-full object-cover object-top" />
      {motion && (
        <video
          ref={video}
          width={width}
          height={height}
          muted
          loop
          playsInline
          preload={near ? 'auto' : 'none'}
          poster={near ? `${src}.webp` : undefined}
          disablePictureInPicture
          aria-hidden="true"
          tabIndex={-1}
          onTimeUpdate={onTimeUpdate && ((e) => onTimeUpdate(e.currentTarget.currentTime))}
          className="absolute inset-0 size-full object-cover object-top"
        >
          <source src={`${src}.webm`} type='video/webm; codecs="vp9"' />
          <source src={`${src}.mp4`} type="video/mp4" />
        </video>
      )}
    </div>
  )
}
